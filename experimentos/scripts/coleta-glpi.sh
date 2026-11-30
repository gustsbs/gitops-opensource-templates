#!/usr/bin/env bash
# Fotografa o estado do GLPI nos três ambientes: imagem e digest de cada
# container, pods, CronJobs, Applications do Argo CD e código HTTP.
# Não altera nada. Uso: ./coleta-glpi.sh <rotulo>
# Variáveis (padrões dos templates):
#   AMBIENTES  namespaces = Applications  (glpi-teste glpi-hml glpi-prod)
#   HOSTS      domínios testados          (glpi.teste.exemplo.edu.br glpi.homologa.exemplo.edu.br glpi.exemplo.edu.br)
#   EVID       pasta das evidências       (./evidencias)
set -euo pipefail
ROT=${1:?informe o rótulo (ex.: antes, teste, homologa, producao, depois)}
read -r -a AMB <<< "${AMBIENTES:-glpi-teste glpi-hml glpi-prod}"
read -r -a HST <<< "${HOSTS:-glpi.teste.exemplo.edu.br glpi.homologa.exemplo.edu.br glpi.exemplo.edu.br}"
EVID=${EVID:-$PWD/evidencias}
D="$EVID/$(date +%Y%m%d-%H%M%S)-$ROT"
mkdir -p "$D"; date -Iseconds > "$D/timestamp.txt"

for ns in "${AMB[@]}"; do
  kubectl -n "$ns" get pods -o jsonpath='{range .items[*]}{.metadata.namespace}{"\t"}{.metadata.name}{"\t"}{.status.phase}{"\t"}{range .status.containerStatuses[*]}{.name}={.image}@{.imageID} r={.restartCount} ready={.ready};{end}{"\n"}{end}' >> "$D/pods.tsv"
  kubectl -n "$ns" get cronjob -o jsonpath='{range .items[*]}{.metadata.namespace}{"\t"}{.metadata.name}{"\t"}{range .spec.jobTemplate.spec.template.spec.containers[*]}{.image} {end}{"\n"}{end}' >> "$D/cronjobs.tsv" 2>/dev/null || true
done
# resumo: ambiente, container, imagem e digest
awk -F'\t' '{n=split($4,c,";"); for(i=1;i<n;i++){nome=c[i]; sub(/=.*/,"",nome); img=c[i]; sub(/^[^=]*=/,"",img); sub(/@.*/,"",img); dg=""; if(match(c[i],/sha256:[0-9a-f]+/)) dg=substr(c[i],RSTART,RLENGTH); print $1"\t"nome"\t"img"\t"dg}}' "$D/pods.tsv" | sort -u > "$D/resumo-imagens.tsv"

if command -v argocd >/dev/null 2>&1; then
  for a in "${AMB[@]}"; do
    argocd app get "$a" -o json | jq -r '[.metadata.name,.status.sync.status,.status.health.status,.status.sync.revision,(.status.operationState.finishedAt // "")]|@tsv'
  done > "$D/argocd.tsv" 2>/dev/null || true
fi

for h in "${HST[@]}"; do
  printf '%s\t%s\n' "$h" "$(curl -sk -o /dev/null -m 20 -w '%{http_code}\t%{time_total}' "https://$h/")"
done > "$D/http.tsv"

echo "== $ROT $(cat "$D/timestamp.txt")"; column -t -s $'\t' "$D/resumo-imagens.tsv"
if [ -s "$D/argocd.tsv" ]; then column -t -s $'\t' "$D/argocd.tsv"; fi
column -t -s $'\t' "$D/http.tsv"
