#!/usr/bin/env bash
# Partie B — Dans la VM cp5g : bash ~/tp/cp/01-installer.sh
# Installe le PLAN DE CONTRÔLE du cœur 5G (sans l'UPF) et enregistre l'abonné de test.
set -euo pipefail
source "$HOME/tp/commun/fonctions.sh"
verifier_vm cp5g

# Identité de la carte SIM du téléphone simulé (valeurs par défaut de UERANSIM)
IMSI="999700000000001"
CLE_K="465B5CE8B199B49FAA5F0A2EE238A6BC"
CLE_OPC="E8ED289DEBA952E4283B54E88E6183CA"

FONCTIONS="nrf scp amf smf ausf udm udr pcf nssf bsf"

pas_de_fenetre_needrestart

etape "1/4 Paquets de base"
sudo apt-get update
installer gnupg curl ca-certificates

etape "2/4 MongoDB : la base de données des abonnés (utilisée par l'UDR)"
if ! command -v mongod >/dev/null 2>&1; then
  curl -fsSL https://www.mongodb.org/static/pgp/server-7.0.asc \
    | sudo gpg --yes --dearmor -o /usr/share/keyrings/mongodb-server-7.0.gpg
  echo "deb [ arch=amd64,arm64 signed-by=/usr/share/keyrings/mongodb-server-7.0.gpg ] https://repo.mongodb.org/apt/ubuntu jammy/mongodb-org/7.0 multiverse" \
    | sudo tee /etc/apt/sources.list.d/mongodb-org-7.0.list >/dev/null
  sudo apt-get update
  installer mongodb-org
fi
sudo systemctl enable --now mongod

etape "3/4 Open5GS : uniquement les fonctions du plan de contrôle"
ajouter_depot_open5gs
PAQUETS=""
for nf in $FONCTIONS; do PAQUETS="$PAQUETS open5gs-$nf"; done
if ! installer $PAQUETS; then
  echo "Paquets séparés indisponibles : installation du paquet complet, puis arrêt de ce qui n'a rien à faire ici."
  installer open5gs
  for s in upfd mmed sgwcd sgwud hssd pcrfd seppd; do
    sudo systemctl disable --now "open5gs-$s" 2>/dev/null || true
  done
fi

etape "4/4 Enregistrement de l'abonné $IMSI dans la base"
curl -fsSL https://raw.githubusercontent.com/open5gs/open5gs/main/misc/db/open5gs-dbctl \
  -o "$HOME/open5gs-dbctl"
chmod +x "$HOME/open5gs-dbctl"
"$HOME/open5gs-dbctl" remove "$IMSI" >/dev/null 2>&1 || true
"$HOME/open5gs-dbctl" add "$IMSI" "$CLE_K" "$CLE_OPC"

echo
echo "Fonctions installées :"
for nf in $FONCTIONS; do
  printf "  %-5s %s\n" "$nf" "$(systemctl is-active open5gs-${nf}d)"
done
echo
echo "Étape suivante : bash ~/tp/cp/02-configurer.sh"
