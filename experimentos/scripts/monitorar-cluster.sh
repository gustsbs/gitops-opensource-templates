#!/usr/bin/env bash
# Amostra CPU e memória dos nós a cada 15 s até Ctrl+C. Ao parar, salva os
# eventos de pull de imagem, que o Kubernetes descarta em cerca de 1 h.
# Uso: ./monitorar-cluster.sh <rotulo>      ex.: ./monitorar-cluster.sh ondas
# IMAGENS: regex das imagens cujos pulls interessam (php-wordpress|php-glpi).
set -u
ROT=${1:?rotulo}
IMAGENS=${IMAGENS:-php-wordpress|php-glpi}
D=${EVID:-$PWD/evidencias}; mkdir -p "$D"
TOP="$D/top-nodes-$ROT.tsv"; EV="$D/eventos-pull-$ROT.tsv"
fim() {
  kubectl get events -A --field-selector reason=Pulled \
    -o jsonpath='{range .items[*]}{.lastTimestamp}{"\t"}{.source.host}{"\t"}{.metadata.namespace}{"\t"}{.message}{"\n"}{end}' \
    | grep -E "$IMAGENS" > "$EV"
  echo; echo "top: $TOP ($(wc -l < "$TOP") linhas) | pulls: $EV"
  grep -c 'Successfully pulled' "$EV" | sed 's/^/  downloads reais: /'
  grep -c 'already present' "$EV" | sed 's/^/  reaproveitamentos do cache: /'
  exit 0
}
trap fim INT TERM
echo "gravando $TOP (Ctrl+C para encerrar e salvar os eventos de pull)"
while true; do
  t=$(date -Iseconds)
  kubectl top nodes --no-headers 2>/dev/null | awk -v t="$t" 'BEGIN{OFS="\t"}{print t,$1,$2,$3,$4,$5}' >> "$TOP"
  sleep 15
done
