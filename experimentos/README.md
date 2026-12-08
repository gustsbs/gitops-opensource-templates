# Experimentos: correções de segurança aplicadas via GitOps

Scripts de coleta e dados anonimizados dos eventos de atualização usados no
artigo *Remediação de vulnerabilidades em frotas de aplicações de código
aberto via GitOps* (SBRC 2027). Os eventos ocorreram em produção, em
out.–nov./2026, numa frota de mais de 400 sites WordPress e no GLPI
operados com os templates deste repositório.

## Eventos

| Id | Data | Correção | Escopo | Pasta em `dados/` |
|---|---|---|---|---|
| QP1 | 26/10 e 28/11 | — (varredura de vulnerabilidades das imagens) | imagens legadas e do modelo | `qp1-exposicao/` |
| E1 | 26/10–02/11 | PHP 8.5.12, com migração para o modelo | 412 sites do namespace legado | `e1-legado/` |
| E2 | 20/11 | nginx 1.30.7 | 414 sites no modelo | `e2-wordpress-nginx-1.30.7/` |
| E3 | 20/11 | nginx 1.30.7 | GLPI: teste, homologação e produção | `e3-glpi-nginx-1.30.7/` |
| E4 | 28/11 | PHP 8.5.13 | 421 sites no modelo | `e4-wordpress-php-8.5.13/` |
| E5 | 28/11 | PHP 8.5.13 | GLPI: teste, homologação e produção | `e5-glpi-php-8.5.13/` |
| QP4 | 08/12 | — (versão do PHP e do nginx em cada imagem, antes e depois de cada evento) | E1 a E5 | `qp4-remediacao/` |

## Scripts (`scripts/`)

Com exceção de `sincronizar-em-ondas.sh`, os scripts só leem estado e gravam
em `./evidencias/` (variável `EVID`). Os padrões seguem os nomes dos templates
(`exemplo.edu.br`, AppProject `wordpress`, namespaces `glpi-*`).

| Script | O que registra | Usado em |
|---|---|---|
| `coleta-estado.sh <rotulo> [--http]` | por site: imagem, digest em execução, reinícios e prontidão do pod; estado no Argo CD; código HTTP e tempo de cada host de Ingress | E2, E4 |
| `coleta-glpi.sh <rotulo>` | o mesmo para os três ambientes do GLPI, por container, e as imagens dos CronJobs | E3, E5 |
| `sonda-http.sh <url> <rotulo>` | uma requisição por segundo (limite 5 s) numa URL | E3, E5 (produção) |
| `sonda-multi.sh <hosts> <rotulo>` | a mesma sonda em vários sites em paralelo, com `resumo.tsv` | E4 |
| `montar-amostra.sh <coleta-antes>` | amostra da sonda: ~3 sites por lote de 25, mais canários e portais | E4 |
| `monitorar-cluster.sh <rotulo>` | CPU e memória dos nós a cada 15 s e, ao parar, os eventos de *pull* de imagem | E2, E4 |
| `trivy-exposicao.sh [imagens.tsv]` | CVEs críticas e altas por imagem (Trivy em contêiner) | QP1 |
| `verificar-versoes.sh [imagens.tsv]` | versão do PHP e do nginx dentro de cada imagem, pelo digest | QP4 |
| `sincronizar-em-ondas.sh` | **aplica** a mudança: sincroniza em lotes as Applications OutOfSync e grava `ondas-<data>.csv` | E2, E4 |

`sincronizar-em-ondas.sh` é o único que altera o cluster: pede ao Argo CD a
sincronização das Applications. Só considera aptas as que divergem apenas
em recursos do tipo permitido (padrão: `Deployment`), para nunca levar junto
um *drift* manual; as demais vão para a lista "revisar à mão". Opções usadas
nos eventos: `--dry-run`, `--canario <app>` (repetível) e
`--lote 25 --pausa 60`; para no primeiro lote que não fique Synced/Healthy
dentro do `--timeout` (600 s). Grava `ondas-<data>.csv` com as colunas
`app,lote,inicio,fim,resultado`. É a mesma versão usada no E2 e no E4.

## Protocolo (E2 e E4)

1. Coleta de linha de base: `coleta-estado.sh antes --http` (no E4, também
   `montar-amostra.sh` e o início de `sonda-multi.sh` e `monitorar-cluster.sh`).
2. *Merge* da nova tag na `base` do repositório GitOps (**T0**): um arquivo,
   uma linha para toda a frota.
3. `--dry-run` depois que a contagem de Applications OutOfSync se estabiliza.
4. Canários: o portal principal (`portal`) e dois sites multisite
   (`site-005`, com tema institucional, e `site-052`); no E4, também
   `site-182`, portal multisite com 61 sites. Critério para seguir: Healthy,
   código HTTP igual ao da linha de base e nenhum erro novo no log.
5. Ondas de 25 Applications com pausa de 60 s.
6. Coleta final `depois --http` pelo menos 10 min após o último lote (no E2,
   a 2 min, o que mediu o aquecimento; os *timeouts* foram retestados em
   `reteste-000.tsv` e consolidados em `http-depois-com-reteste.tsv`).

No GLPI (E3 e E5) a mesma imagem é promovida de teste para homologação e
produção por *merge request*; `coleta-glpi.sh` roda a cada etapa e
`sonda-http.sh` acompanha a sincronização da produção.

## Onde está cada métrica

| Métrica do artigo | Arquivos |
|---|---|
| Heterogeneidade e CVEs por imagem (QP1) | `qp1-exposicao/resumo.tsv`, `cves/*.tsv`, `e1-legado/imagens-legado.tsv` |
| Ritmo de migração do E1 (overlays criados por dia) | `e1-legado/overlays-criacao.tsv` |
| Esforço (arquivos e linhas alterados) | histórico do repositório GitOps (não incluído); descrito no artigo |
| Tempo de propagação (T0 → último lote Healthy) | `ondas-*.csv`, `ondas-log.txt`, `argocd-apps.tsv` (`finishedAt`) |
| Taxa de sucesso | `ondas-*.csv`, `dry-run.txt`, `*/resumo-argocd.txt` |
| Indisponibilidade (hosts com HTTP pior que na linha de base) | `*-antes/http.tsv` × `*-depois/http.tsv` ou `http-depois-com-reteste.tsv` |
| Janela de troca por site (E4) | `sonda-ondas-*/<host>.tsv`, `sonda-ondas-*/resumo.tsv` |
| Remediação (versão corrigida em execução) | `qp4-remediacao/versoes.tsv` × digests em execução de cada evento |
| Rastreabilidade (digest em execução = publicado) | `*/resumo-digests.txt`, `*/pods-*.tsv`, `*/resumo-imagens.tsv` (GLPI) |
| Carga e reaproveitamento de cache | `top-nodes*.tsv`, `eventos-pull*.tsv` |

Exemplos:

```bash
# E1: overlays criados por dia durante a migração
cut -f1 dados/e1-legado/overlays-criacao.tsv | sed 1d | sort | uniq -c

cd dados/e4-wordpress-php-8.5.13
# hosts com código HTTP diferente da linha de base
join -t $'\t' <(cut -f1,2 20261128-131745-antes/http.tsv | sort) \
              <(sort http-depois-com-reteste.tsv) | awk -F'\t' '$2!=$3'
# lotes, duração de cada lote e resultado
awk -F, 'NR>1{print $2,$3,$4,$5}' ondas-20261128-134054.csv | sort -u -n
# disponibilidade agregada da sonda (E4)
awk -F'\t' 'NR>1{n+=$2;x+=$3}END{printf "%d req, %d falhas\n",n,x}' sonda-ondas-*/resumo.tsv
```

## Anonimização

Os dados foram coletados no ambiente de produção e anonimizados antes da
publicação, de forma consistente entre todos os arquivos:

- sites: `site-NNN`, numerados na ordem alfabética dos nomes originais (a
  mesma ordem das ondas); o portal principal é `portal`. Namespaces
  (`site-NNN-prod`), Applications (`wordpress-site-NNN-prod`) e domínios
  (`site-NNN.exemplo.edu.br`) usam o mesmo pseudônimo;
- GLPI: `glpi-teste`, `glpi-hml`, `glpi-prod` e `glpi.*.exemplo.edu.br`;
- registry: `registry.exemplo.edu.br/dev/...` (imagens do modelo),
  `.../legado/...` (imagens do namespace legado) e `.../externo/app-propria/...`
  (o único site com imagem própria);
- nós do cluster: `admN` (plano de controle) e `wrkN` (trabalho).

Digests de imagem, hashes de commit, horários e códigos HTTP foram mantidos.
Como o portal deixou de ocupar sua posição alfabética original, a amostra
gerada por `montar-amostra.sh` sobre estes dados difere em um site da usada
no E4 (`e4-.../amostra-hosts.txt`, que é a amostra real).

Não foram publicados: as anotações operacionais de cada experimento (caminhos
internos, correções feitas em sites específicos), os manifestos do namespace
legado e o JSON completo do Trivy, que inclui metadados das imagens; de cada
varredura ficou a lista de CVEs (`cves/*.tsv`).

## Limitações conhecidas

- `e4-.../dry-run.txt` foi truncado na gravação (`tee` + `head`); a contagem
  de aptas está na primeira linha, e a lista completa, nos `ondas-*.csv`.
- A sonda mede a página inicial, a 1 req/s, da rede interna; não cobre
  sessões autenticadas nem requisições longas.
- A varredura do Trivy cobre os pacotes do sistema operacional; o PHP
  compilado na imagem oficial não é avaliado.
