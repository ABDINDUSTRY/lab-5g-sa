#!/usr/bin/env bash
# Partie D — Dans la VM ran5g : bash ~/tp/ran/03-demarrer.sh
# Démarre l'antenne, attend qu'elle soit acceptée par l'AMF, puis allume le téléphone.
set -euo pipefail
source "$HOME/tp/commun/fonctions.sh"
verifier_vm ran5g

BUILD="$HOME/UERANSIM/build"
CONFIG="$HOME/UERANSIM/config"
LOGS="$HOME/logs-5g"
mkdir -p "$LOGS"

# On repart de zéro si une antenne ou un téléphone tourne déjà
sudo pkill -f nr-ue 2>/dev/null || true
pkill -f nr-gnb 2>/dev/null || true
sleep 1

etape "1/2 Démarrage de l'antenne (gNB) et NG Setup avec l'AMF"
nohup "$BUILD/nr-gnb" -c "$CONFIG/tp-gnb.yaml" > "$LOGS/gnb.log" 2>&1 &
for _ in $(seq 1 15); do
  grep -q "NG Setup procedure is successful" "$LOGS/gnb.log" && break
  sleep 1
done
if ! grep -q "NG Setup procedure is successful" "$LOGS/gnb.log"; then
  echo "L'antenne n'a pas été acceptée par l'AMF. Fin du journal :"
  tail -n 15 "$LOGS/gnb.log"
  exit 1
fi
echo "Antenne acceptée par l'AMF."

etape "2/2 Allumage du téléphone (UE) : enregistrement puis ouverture de session"
sudo nohup "$BUILD/nr-ue" -c "$CONFIG/tp-ue.yaml" > "$LOGS/ue.log" 2>&1 &
for _ in $(seq 1 20); do
  if ip -4 addr show uesimtun0 >/dev/null 2>&1; then
    echo "Téléphone connecté. Adresse IP attribuée par le SMF :"
    ip -4 -o addr show uesimtun0 | awk '{print "  " $4}'
    echo
    echo "Essaie : ping -I uesimtun0 -c 3 8.8.8.8"
    exit 0
  fi
  sleep 1
done
echo "Le téléphone n'a pas obtenu de session. Fin du journal :"
tail -n 15 "$LOGS/ue.log"
exit 1
