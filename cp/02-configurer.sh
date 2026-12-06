#!/usr/bin/env bash
# Partie B — Dans la VM cp5g : bash ~/tp/cp/02-configurer.sh
# Ouvre le plan de contrôle vers les autres VM : l'AMF vers l'antenne (N2), le SMF vers l'UPF (N4).
# À relancer si les adresses IP du labo changent.
set -euo pipefail
source "$HOME/tp/commun/fonctions.sh"
verifier_vm cp5g
charger_ips

cd /etc/open5gs
partir_de_l_original amf.yaml
partir_de_l_original smf.yaml

etape "1/3 AMF : écouter les antennes (NGAP, lien N2) sur l'adresse réseau de cp5g"
# Dans le bloc "ngap:", la première ligne "- address:" passe de 127.0.0.5 à CP_IP
sudo sed -i "/^ *ngap:/,/^ *- address:/ s/address: .*/address: $CP_IP/" amf.yaml

etape "2/3 SMF : écouter l'UPF (PFCP, lien N4) sur l'adresse réseau de cp5g"
sudo sed -i "/^ *pfcp:/,/^ *- address:/ s/address: .*/address: $CP_IP/" smf.yaml

etape "3/3 SMF : indiquer où se trouve l'UPF (sur up5g)"
sudo sed -i "/^ *upf:/,/^ *- address:/ s/address: .*/address: $UP_IP/" smf.yaml

montrer_modifications amf.yaml
montrer_modifications smf.yaml

grep -q "$CP_IP" amf.yaml || { echo "ERREUR : amf.yaml n'a pas été modifié"; exit 1; }
grep -q "$UP_IP" smf.yaml || { echo "ERREUR : smf.yaml n'a pas été modifié"; exit 1; }

etape "Redémarrage des fonctions (l'annuaire NRF d'abord)"
for nf in nrf scp amf smf ausf udm udr pcf nssf bsf; do
  sudo systemctl restart "open5gs-${nf}d"
done
sleep 3

echo
echo "Ports d'écoute vers l'extérieur :"
sudo ss -lnSp | grep 38412 | awk '{print "  NGAP (N2, SCTP) : " $4}' || echo "  NGAP : PAS EN ÉCOUTE"
sudo ss -lnup | grep 8805 | grep "$CP_IP" | awk '{print "  PFCP (N4, UDP)  : " $4}' || echo "  PFCP : PAS EN ÉCOUTE"
echo
echo "Plan de contrôle prêt. Passe à la partie C (VM up5g)."
