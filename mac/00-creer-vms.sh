#!/usr/bin/env bash
# Partie A — À lancer SUR LE MAC : bash ~/tp-5g/mac/00-creer-vms.sh
# Crée les trois VM du labo, leur partage le dossier tp-5g et note leurs adresses IP dans ips.env.
# Le script peut être relancé sans risque (par exemple si les adresses ont changé).
set -euo pipefail

cd "$(dirname "$0")/.."
TP_DIR="$(pwd)"

creer_vm() {   # nom, processeurs, mémoire, disque
  local nom="$1"
  if multipass info "$nom" >/dev/null 2>&1; then
    echo "La VM $nom existe déjà."
    multipass start "$nom" >/dev/null 2>&1 || true
  else
    echo "Création de la VM $nom ($2 CPU, $3 de mémoire)..."
    multipass launch 22.04 --name "$nom" --cpus "$2" --memory "$3" --disk "$4"
  fi
  # Le dossier tp-5g du Mac apparaît dans la VM sous ~/tp
  if ! multipass info "$nom" | grep -q "/home/ubuntu/tp"; then
    multipass mount "$TP_DIR" "$nom:/home/ubuntu/tp"
  fi
}

creer_vm cp5g  2 2G 10G   # plan de contrôle
creer_vm up5g  1 1G 8G    # plan usager (UPF)
creer_vm ran5g 2 2G 10G   # accès radio (antenne + téléphone simulés)

ip_de() { multipass list --format csv | awk -F, -v n="$1" '$1==n {print $3}'; }
CP_IP="$(ip_de cp5g)"
UP_IP="$(ip_de up5g)"
RAN_IP="$(ip_de ran5g)"

if [ -z "$CP_IP" ] || [ -z "$UP_IP" ] || [ -z "$RAN_IP" ]; then
  echo "Impossible de lire une adresse IP. Vérifie avec : multipass list"
  exit 1
fi

cat > "$TP_DIR/ips.env" <<EOF
# Adresses des VM du labo, écrites par mac/00-creer-vms.sh
CP_IP=$CP_IP
UP_IP=$UP_IP
RAN_IP=$RAN_IP
EOF

echo
echo "Labo prêt :"
echo "  cp5g  (plan de contrôle) : $CP_IP"
echo "  up5g  (plan usager)      : $UP_IP"
echo "  ran5g (accès radio)      : $RAN_IP"
echo
echo "Adresses enregistrées dans $TP_DIR/ips.env"
