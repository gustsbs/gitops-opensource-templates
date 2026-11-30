#!/usr/bin/env bash
# Varredura de vulnerabilidades (CRITICAL e HIGH) das imagens legadas e atuais
# com o Trivy em contêiner. Só lê: baixa as imagens e gera relatórios.
# Requer: docker logado no registry da instituição (docker login), python3, internet
# (o Trivy baixa a base de vulnerabilidades na primeira execução).
# Uso: ./trivy-exposicao.sh [imagens.tsv]
#   imagens.tsv: grupo<TAB>imagem<TAB>número de sites (ver ../dados/qp1-exposicao)
# Os resultados ficam em ./resultados-<data>/ (resumo.tsv, json/, versão e base do Trivy).
set -uo pipefail
LISTA=$(realpath "${1:-imagens.tsv}")
TRIVY_IMG=${TRIVY_IMG:-aquasec/trivy:latest}
OUT=resultados-$(date +%Y%m%d-%H%M); mkdir -p "$OUT/json"
CACHE="$PWD/.trivy-cache"; mkdir -p "$CACHE"
trivy(){ docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
           -v "$CACHE":/root/.cache/trivy "$TRIVY_IMG" "$@"; }

docker pull -q "$TRIVY_IMG" >/dev/null
trivy --version > "$OUT/trivy-versao.txt" 2>&1
echo "Trivy: $(head -1 "$OUT/trivy-versao.txt")"

grep -v '^#' "$LISTA" | while IFS=$'\t' read -r grupo img _sites; do
  [ -z "$img" ] && continue
  nome=$(echo "$img" | sed 's#.*/##; s#:#_#')
  printf '%-16s %-70s ' "$grupo" "$img"
  if ! docker pull -q "$img" >/dev/null 2>"$OUT/json/$nome.pull-erro"; then
    echo "FALHOU o pull (ver json/$nome.pull-erro)"; continue
  fi
  rm -f "$OUT/json/$nome.pull-erro"
  docker image inspect "$img" --format '{{index .RepoDigests 0}}	{{.Created}}' > "$OUT/json/$nome.digest"
  trivy image --quiet --image-src docker --scanners vuln \
        --severity CRITICAL,HIGH --format json "$img" > "$OUT/json/$nome.json" 2>"$OUT/json/$nome.err" \
    && echo ok || echo "FALHOU a varredura (ver json/$nome.err)"
done

# Base de vulnerabilidades usada (data de atualização)
trivy image --download-db-only --quiet >/dev/null 2>&1
docker run --rm -v "$CACHE":/root/.cache/trivy --entrypoint cat "$TRIVY_IMG" \
  /root/.cache/trivy/db/metadata.json > "$OUT/trivy-db-metadata.json" 2>/dev/null || true

python3 - "$OUT" "$LISTA" <<'PY'
import json,sys,os,glob,csv
out=sys.argv[1]
linhas=[l.rstrip('\n').split('\t') for l in open(sys.argv[2]) if l.strip() and not l.startswith('#')]
res=[]
for grupo,img,sites in linhas:
    nome=img.split('/')[-1].replace(':','_')
    f=f"{out}/json/{nome}.json"
    if not os.path.exists(f) or os.path.getsize(f)==0: res.append([grupo,img,sites,'','','','','','','','']); continue
    d=json.load(open(f)); vis=set(); c={('CRITICAL',0):0,('CRITICAL',1):0,('HIGH',0):0,('HIGH',1):0}
    for r in d.get('Results',[]) or []:
        for v in r.get('Vulnerabilities',[]) or []:
            k=(v['VulnerabilityID'],v['PkgName'],v.get('InstalledVersion'))
            if k in vis: continue
            vis.add(k); fix=1 if v.get('FixedVersion') else 0
            c[(v['Severity'],fix)]+=1
    os_=d.get('Metadata',{}).get('OS',{}); osn=f"{os_.get('Family','')} {os_.get('Name','')}".strip()
    crit=c[('CRITICAL',0)]+c[('CRITICAL',1)]; high=c[('HIGH',0)]+c[('HIGH',1)]
    dg=open(f"{out}/json/{nome}.digest").read().strip().split('\t')
    res.append([grupo,img,sites,osn,crit,c[('CRITICAL',1)],high,c[('HIGH',1)],
                int(sites)*(crit),dg[0].split('@')[-1][:19],dg[1][:10] if len(dg)>1 else ''])
cab=['grupo','imagem','sites','so','criticas','criticas_com_correcao','altas','altas_com_correcao','criticas_x_sites','digest','criada_em']
with open(f"{out}/resumo.tsv",'w') as fh:
    w=csv.writer(fh,delimiter='\t'); w.writerow(cab); w.writerows(res)
for r in [cab]+res: print('\t'.join(map(str,r)))
PY
echo; echo "Resultados em $OUT/ (resumo.tsv, json/, trivy-versao.txt, trivy-db-metadata.json)"
