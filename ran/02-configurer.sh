#!/usr/bin/env bash
# Partie D — Dans la VM ran5g : bash ~/tp/ran/02-configurer.sh
# Prépare les configurations de l'antenne (tp-gnb.yaml) et du téléphone (tp-ue.yaml).
set -euo pipefail
source "$HOME/tp/commun/fonctions.sh"
verifier_vm ran5g
charger_ips

cd "$HOME/UERANSIM/config"

etape "1/2 Antenne (gNB) : copie de open5gs-gnb.yaml vers tp-gnb.yaml, puis 3 modifications"
cp open5gs-gnb.yaml tp-gnb.yaml
# Adresse de l'antenne pour la signalisation (N2) et pour le tunnel de données (N3)
sed -i "s/^ngapIp: [0-9.]*/ngapIp: $RAN_IP/" tp-gnb.yaml
sed -i "s/^gtpIp: [0-9.]*/gtpIp: $RAN_IP/" tp-gnb.yaml
# Adresse de l'AMF à contacter : celle de cp5g
sed -i "s/- address: 127.0.0.5/- address: $CP_IP/" tp-gnb.yaml
echo "--- Modifications (lignes - : avant, lignes + : après)"
diff -u open5gs-gnb.yaml tp-gnb.yaml | grep -E '^[-+][a-z ]' || true
grep -q "$CP_IP" tp-gnb.yaml || { echo "ERREUR : tp-gnb.yaml n'a pas été modifié"; exit 1; }

etape "2/2 Téléphone (UE) : copie de open5gs-ue.yaml vers tp-ue.yaml, sans modification"
# Le téléphone parle à l'antenne sur 127.0.0.1 : ils sont sur la même VM (la radio est simulée).
cp open5gs-ue.yaml tp-ue.yaml
grep -E "^(supi|mcc|mnc|key|op):" tp-ue.yaml | sed 's/^/  /'

echo
echo "Étape suivante : bash ~/tp/ran/03-demarrer.sh"
