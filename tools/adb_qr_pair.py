#!/usr/bin/env python3
"""
adb_qr_pair.py — pareia e conecta um device Android via wireless debugging
mostrando um QR code, sem digitar IP nem código.

Como funciona (Android 11+, "Parear com QR code" em Ajustes → Opções do
desenvolvedor → Depuração sem fio):

  1. Gera um nome+senha aleatórios e monta o QR no formato que a própria
     tela de pareamento do Android já sabe ler: `WIFI:T:ADB;S:<nome>;P:<senha>;;`
  2. Você escaneia esse QR com a câmera do Android (não com o celular fora
     do app de câmera — é a tela nativa "Parear com QR code" que escaneia).
  3. O Android passa a anunciar um serviço mDNS `_adb-tls-pairing._tcp`
     usando esse mesmo nome/senha — a gente descobre isso na rede local
     (python-zeroconf) e chama `adb pair <ip>:<porta> <senha>` de verdade.
     Toda a criptografia do pareamento (SPAKE2/TLS) já é feita pelo próprio
     `adb` — este script nunca reimplementa nada disso, só automatiza achar
     IP/porta e digitar por você.
  4. Depois de pareado, descobre o serviço `_adb-tls-connect._tcp` (sempre
     anunciado enquanto "Depuração sem fio" estiver ligada) e roda
     `adb connect <ip>:<porta>` sozinho.

Uso:
  python3 adb_qr_pair.py            # pareia (QR) + conecta
  python3 adb_qr_pair.py --connect-only   # já pareado antes, só reconecta
                                            # (útil pq a porta muda toda vez
                                            # que a Depuração sem fio é
                                            # religada)

Requer: `adb` no PATH, e os pacotes em requirements.txt
(`pip install -r requirements.txt`).
"""

from __future__ import annotations

import argparse
import secrets
import shutil
import string
import subprocess
import sys
import time
from dataclasses import dataclass

try:
    import qrcode
    from zeroconf import ServiceBrowser, ServiceListener, Zeroconf
except ImportError:
    print(
        "Faltam dependências. Roda:\n"
        "  pip install -r requirements.txt\n"
        "(a partir de mobile/tools/)",
        file=sys.stderr,
    )
    sys.exit(1)

PAIRING_SERVICE = "_adb-tls-pairing._tcp.local."
CONNECT_SERVICE = "_adb-tls-connect._tcp.local."
DISCOVERY_TIMEOUT_S = 120


@dataclass
class DiscoveredService:
    ip: str
    port: int


class _SingleServiceListener(ServiceListener):
    """Escuta um tipo de serviço mDNS e guarda o primeiro que aparecer."""

    def __init__(self, expected_name: str | None = None) -> None:
        self.found: DiscoveredService | None = None
        # Quando setado, ignora qualquer serviço cujo nome mDNS não bata com
        # o nosso — sem isso, se o celular tiver a OUTRA tela de pareamento
        # ("Parear com código", a de 6 dígitos) aberta/recente ao mesmo
        # tempo, o browser pode pegar aquele serviço em vez do nosso (senha
        # diferente) e o `adb pair` falha com "protocol fault" (bug
        # conhecido, ver github.com/kristjan/adbqr/issues/1).
        self._expected_name = expected_name

    def add_service(self, zc: Zeroconf, type_: str, name: str) -> None:
        if self.found is not None:
            return
        if self._expected_name is not None and not name.startswith(self._expected_name):
            return
        info = zc.get_service_info(type_, name)
        if info is None:
            return
        addresses = info.parsed_addresses()
        if not addresses:
            return
        self.found = DiscoveredService(ip=addresses[0], port=info.port)

    def update_service(self, zc: Zeroconf, type_: str, name: str) -> None:
        pass

    def remove_service(self, zc: Zeroconf, type_: str, name: str) -> None:
        pass


def _wait_for_service(
    service_type: str, timeout_s: int, prompt: str, expected_name: str | None = None
) -> DiscoveredService:
    zeroconf = Zeroconf()
    listener = _SingleServiceListener(expected_name=expected_name)
    ServiceBrowser(zeroconf, service_type, listener)
    print(prompt)
    try:
        deadline = time.monotonic() + timeout_s
        while listener.found is None and time.monotonic() < deadline:
            time.sleep(0.3)
    finally:
        zeroconf.close()

    if listener.found is None:
        print(
            f"\nNinguém anunciou {service_type} em {timeout_s}s. "
            "Confere se o celular e este computador estão na mesma rede wifi "
            "e se a Depuração sem fio está ligada.",
            file=sys.stderr,
        )
        sys.exit(1)
    return listener.found


def _random_name(prefix: str = "domus") -> str:
    suffix = "".join(secrets.choice(string.ascii_lowercase + string.digits) for _ in range(6))
    return f"{prefix}-{suffix}"


def _random_password(length: int = 12) -> str:
    alphabet = string.ascii_letters + string.digits
    return "".join(secrets.choice(alphabet) for _ in range(length))


def _print_qr(payload: str) -> None:
    qr = qrcode.QRCode(border=1)
    qr.add_data(payload)
    qr.make(fit=True)
    qr.print_ascii(invert=True)


def _warn_if_vpn_active() -> None:
    # VPN corporativa (ex: FortiClient/openfortivpn) costuma empurrar uma
    # 2ª rota default (interface ppp0/utunN) que briga com a da wifi normal
    # — isso já quebrou o handshake de pareamento numa sessão real (latência
    # de LAN local foi pra ~200ms e o `adb pair` deu "protocol fault").
    # Best-effort: só roda em macOS/Linux com `netstat -rn`; se falhar por
    # qualquer motivo, ignora silenciosamente (não é crítico pro fluxo).
    try:
        result = subprocess.run(["netstat", "-rn", "-f", "inet"], capture_output=True, text=True, timeout=3)
        default_lines = [line for line in result.stdout.splitlines() if line.startswith("default")]
        vpn_ifaces = [line for line in default_lines if any(tag in line for tag in ("ppp", "utun", "tun"))]
        if len(default_lines) > 1 and vpn_ifaces:
            print(
                "⚠️  Detectei mais de uma rota default (parece VPN ativa — "
                f"{vpn_ifaces[0].split()[-1]}). VPN corporativa pode quebrar o "
                "pareamento/conexão local. Se der erro de rede ou "
                "'protocol fault', desconecta a VPN e tenta de novo.\n",
                file=sys.stderr,
            )
    except Exception:
        pass


def _run_adb(*args: str) -> subprocess.CompletedProcess:
    if shutil.which("adb") is None:
        print("`adb` não está no PATH. Instala o Android platform-tools primeiro.", file=sys.stderr)
        sys.exit(1)
    result = subprocess.run(["adb", *args], capture_output=True, text=True)
    print(result.stdout.strip())
    if result.returncode != 0:
        print(result.stderr.strip(), file=sys.stderr)
    return result


def pair() -> bool:
    name = _random_name()
    password = _random_password()
    payload = f"WIFI:T:ADB;S:{name};P:{password};;"

    print("Escaneia esse QR em: Ajustes → Opções do desenvolvedor → Depuração")
    print("sem fio → Parear dispositivo com código → (ícone de QR no topo)")
    print(
        "IMPORTANTE: feche a tela de 'Parear dispositivo com código' (a de "
        "6 dígitos) se ela já estiver aberta — os dois anúncios ao mesmo "
        "tempo confundem a descoberta.\n"
    )
    _print_qr(payload)
    print(f"\n(serviço: {name})\n")

    service = _wait_for_service(
        PAIRING_SERVICE,
        DISCOVERY_TIMEOUT_S,
        "Aguardando o celular escanear e anunciar o pareamento...",
        expected_name=name,
    )
    print(f"Achou {service.ip}:{service.port} — pareando...")
    result = _run_adb("pair", f"{service.ip}:{service.port}", password)
    return result.returncode == 0


def connect() -> None:
    service = _wait_for_service(
        CONNECT_SERVICE,
        DISCOVERY_TIMEOUT_S,
        "Procurando o device na rede (Depuração sem fio precisa estar ligada)...",
    )
    print(f"Achou {service.ip}:{service.port} — conectando...")
    _run_adb("connect", f"{service.ip}:{service.port}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument(
        "--connect-only",
        action="store_true",
        help="pula o QR/pareamento — usa quando o device já foi pareado antes",
    )
    args = parser.parse_args()

    _warn_if_vpn_active()

    if not args.connect_only:
        if not pair():
            print("\nPareamento falhou — não adianta tentar conectar. Tenta de novo.", file=sys.stderr)
            sys.exit(1)
    connect()
    print("\n--- adb devices -l ---")
    _run_adb("devices", "-l")


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\nCancelado.")
        sys.exit(130)
