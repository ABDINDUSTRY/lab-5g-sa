#!/usr/bin/env bash
# Partie C — Dans la VM up5g : bash ~/tp/up/02-configurer.sh
# Ouvre l'UPF vers le SMF (N4) et vers l'antenne (N3), puis donne Internet aux téléphones (N6).
# À relancer après un redémarrage de la VM : les règles de NAT ne sont pas conservées.
set -euo pipefail
source "$HOME/tp/commun/fonctions.sh"
verifier_vm up5g
charger_ips

cd /etc/open5gs
partir_de_l_original upf.yaml

etape "1/4 UPF : recevoir les ordres du SMF (PFCP, lien N4) sur l'adresse réseau de up5g"
sudo sed -i "/^ *pfcp:/,/^ *- address:/ s/address: .*/address: $UP_IP/" upf.yaml

etape "2/4 UPF : recevoir le tunnel de l'antenne (GTP-U, lien N3) sur l'adresse réseau de up5g"
sudo sed -i "/^ *gtpu:/,/^ *- address:/ s/address: .*/address: $UP_IP/" upf.yaml

montrer_modifications upf.yaml
grep -q "$UP_IP" upf.yaml || { echo "ERREUR : upf.yaml n'a pas été modifié"; exit 1; }

etape "3/4 Interface ogstun : la porte de sortie des téléphones (10.45.0.1)"
if ! ip link show ogstun >/dev/null 2>&1; then
  sudo ip tuntap add name ogstun mode tun
  sudo ip addr add 10.45.0.1/16 dev ogstun
fi
sudo ip link set ogstun up

etape "4/4 Lien N6 : routage et NAT vers Internet"
# Autoriser Linux à faire passer des paquets d'une interface à l'autre (rôle de routeur)
sudo sysctl -w net.ipv4.ip_forward=1
# Remplacer l'adresse privée du téléphone (10.45.x.x) par celle de up5g en sortie
sudo iptables -t nat -C POSTROUTING -s 10.45.0.0/16 ! -o ogstun -j MASQUERADE 2>/dev/null \
  || sudo iptables -t nat -A POSTROUTING -s 10.45.0.0/16 ! -o ogstun -j MASQUERADE
sudo iptables -P FORWARD ACCEPT

sudo systemctl restart open5gs-upfd
sleep 2

echo
echo "UPF : $(systemctl is-active open5gs-upfd)"
ip -4 -o addr show ogstun | awk '{print "ogstun : " $4}'
echo
echo "Vérifie dans cp5g que le SMF s'est associé à l'UPF :"
echo "  sudo grep -i 'associated' /var/log/open5gs/smf.log | tail -n 3"
