#!/usr/bin/env bash
# Dans la VM ran5g : bash ~/tp/ran/04-arreter.sh
# Éteint le téléphone et l'antenne simulés (le cœur continue de tourner sur cp5g et up5g).
sudo pkill -f nr-ue 2>/dev/null || true
pkill -f nr-gnb 2>/dev/null || true
echo "Téléphone et antenne arrêtés."
