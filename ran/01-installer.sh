#!/usr/bin/env bash
# Partie D — Dans la VM ran5g : bash ~/tp/ran/01-installer.sh
# Compile UERANSIM, qui simule une antenne 5G (gNB) et un téléphone (UE). Compter 5 à 10 minutes.
set -euo pipefail
source "$HOME/tp/commun/fonctions.sh"
verifier_vm ran5g
pas_de_fenetre_needrestart

etape "1/3 Outils de compilation et bibliothèque SCTP (protocole du lien N2)"
sudo apt-get update
installer make gcc g++ git libsctp-dev lksctp-tools iproute2 tcpdump
sudo snap install cmake --classic

etape "2/3 Téléchargement de UERANSIM"
[ -d "$HOME/UERANSIM" ] || git clone https://github.com/aligungr/UERANSIM "$HOME/UERANSIM"

etape "3/3 Compilation (5 à 10 minutes)"
make -C "$HOME/UERANSIM"

ls "$HOME/UERANSIM/build/" | grep -E "nr-gnb|nr-ue" | sed 's/^/  programme prêt : /'
echo "Étape suivante : bash ~/tp/ran/02-configurer.sh"
