#!/usr/bin/env bash
# Fotografa o estado dos sites WordPress do modelo GitOps: imagem, digest
# (imageID), reinícios e prontidão de cada pod; estado das Applications no
# Argo CD; e, com --http, o código HTTP de cada host de Ingress.
# Não altera nada no cluster nem no Argo CD.
#
# Uso:  ./coleta-estado.sh <rotulo> [--http]
#   rotulo: antes | canario | lote-N | depois
# Variáveis (padrões dos templates):
#   SEL       seletor dos pods       (app.kubernetes.io/part-of=wordpress,app.kubernetes.io/name=wordpress)
#   CONT      container registrado   (wordpress-fpm; use nginx para uma correção do nginx)
#   PROJETO   AppProject do Argo CD  (wordpress)
#   EVID      pasta das evidências   (./evidencias)
# Requer: kubectl (contexto do cluster), jq, curl; argocd (logado) opcional.
set -euo pipefail

ROT=${1:?informe o rótulo: antes | canario | lote-N | depois}
HTTP=${2:-}
SEL=${SEL:-app.kubernetes.io/part-of=wordpress,app.kubernetes.io/name=wordpress}
CONT=${CONT:-wordpress-fpm}
PROJETO=${PROJETO:-wordpress}
EVID=${EVID:-$PWD/evidencias}
D="$EVID/$(date +%Y%m%d-%H%M%S)-$ROT"
mkdir -p "$D"
date -Iseconds > "$D/timestamp.txt"
kubectl config current-context > "$D/contexto.txt"

# 1. Imagem, digest, reinícios e prontidão do container $CONT de cada pod
kubectl get pods -A -l "$SEL" -o jsonpath='{range .items[*]}{.metadata.namespace}{"\t"}{.metadata.name}{"\t"}{.status.phase}{"\t"}{range .status.containerStatuses[?(@.name=="'"$CONT"'")]}{.image}{"\t"}{.imageID}{"\t"}{.restartCount}{"\t"}{.ready}{end}{"\n"}{end}' \
  > "$D/pods-$CONT.tsv"
cut -f4 "$D/pods-$CONT.tsv" | sort | uniq -c | sort -rn > "$D/resumo-imagens.txt"
cut -f5 "$D/pods-$CONT.tsv" | sed 's/.*@//' | sort | uniq -c | sort -rn > "$D/resumo-digests.txt"
awk -F'\t' '$7!="true"' "$D/pods-$CONT.tsv" > "$D/pods-nao-prontos.tsv" || true

# 2. Estado das Applications no Argo CD (se o CLI estiver logado)
if command -v argocd >/dev/null 2>&1 && argocd app list -p "$PROJETO" -o name >/dev/null 2>&1; then
  argocd app list -p "$PROJETO" -o json \
    | jq -r '.[] | [.metadata.name, .status.sync.status, .status.health.status, (.status.sync.revision // ""), (.status.operationState.finishedAt // "")] | @tsv' \
    > "$D/argocd-apps.tsv"
  cut -f2,3 "$D/argocd-apps.tsv" | sort | uniq -c > "$D/resumo-argocd.txt"
fi

# 3. Código HTTP e tempo de cada host de Ingress dos namespaces coletados
if [ "$HTTP" = "--http" ]; then
  cut -f1 "$D/pods-$CONT.tsv" | sort -u > "$D/namespaces.txt"
  kubectl get ingress -A -o json \
    | jq -r --rawfile ns "$D/namespaces.txt" '($ns | split("\n")) as $l | .items[] | select(.metadata.namespace as $n | $l | index($n)) | .spec.rules[]?.host' \
    | sort -u > "$D/hosts.txt"
  # shellcheck disable=SC2016  # o $1 é expandido pelo sh -c, não aqui
  xargs -P 20 -I{} sh -c 'printf "%s\t%s\n" "$1" "$(curl -sk -o /dev/null -m 15 -w "%{http_code}\t%{time_total}" "https://$1/")"' _ {} \
    < "$D/hosts.txt" | sort > "$D/http.tsv"
  cut -f2 "$D/http.tsv" | sort | uniq -c | sort -rn > "$D/resumo-http.txt"
fi

echo "== $ROT  $(cat "$D/timestamp.txt")  ($D)"
echo "-- imagens $CONT:";  cat "$D/resumo-imagens.txt"
echo "-- pods não prontos: $(wc -l < "$D/pods-nao-prontos.tsv")"
if [ -f "$D/resumo-argocd.txt" ]; then echo "-- Argo CD (sync health):"; cat "$D/resumo-argocd.txt"; fi
if [ -f "$D/resumo-http.txt" ]; then echo "-- HTTP:"; cat "$D/resumo-http.txt"; fi
