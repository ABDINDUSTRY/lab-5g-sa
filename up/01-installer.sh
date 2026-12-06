#!/usr/bin/env bash
# Partie C — Dans la VM up5g : bash ~/tp/up/01-installer.sh
# Installe uniquement l'UPF, la fonction du plan usager.
set -euo pipefail
source "$HOME/tp/commun/fonctions.sh"
verifier_vm up5g
pas_de_fenetre_needrestart

etape "1/2 Paquets de base (dont tcpdump pour observer le trafic)"
sudo apt-get update
installer curl tcpdump iptables

etape "2/2 Open5GS : uniquement l'UPF"
ajouter_depot_open5gs
if ! installer open5gs-upf; then
  echo "Paquet séparé indisponible : installation du paquet complet, puis arrêt de tout sauf l'UPF."
  installer open5gs
  for s in nrfd scpd amfd smfd ausfd udmd udrd pcfd nssfd bsfd mmed sgwcd sgwud hssd pcrfd seppd; do
    sudo systemctl disable --now "open5gs-$s" 2>/dev/null || true
  done
fi

echo
echo "UPF : $(systemctl is-active open5gs-upfd)"
echo "Étape suivante : bash ~/tp/up/02-configurer.sh"
