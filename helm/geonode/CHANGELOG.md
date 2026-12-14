# Mudanças do chart geonode

As versões seguem o `version` do `Chart.yaml`. Detalhes de cada opção estão no [`values.yaml`](values.yaml) e no [README](README.md).

## 0.9.2

Sem mudança nos templates nem nos values padrão: um upgrade a partir da 0.9.1 não altera os recursos do cluster.

- **`examples/values-opengeosgb.yaml`:** django e celery na `opengeosgb-geonode:1.0.3`, que corrige a página de contas sociais do perfil (`/account/3rdparty/`).
- **README, "Upgrade":** como trocar o endereço público (`ingress.hostname`, TLS ou proxy externo) de uma instalação existente. O `helm upgrade` muda o `SITEURL` e o GeoServer, mas o domínio do Site, a URI de redirecionamento do OAuth2 do GeoServer e as URLs gravadas no banco precisam do `migrate_baseurl` e do `sync_geonode_datasets --updatemetadata`. Testado no minikube, trocando `geonode.<ip>.nip.io` (http) por um domínio com TLS.

## 0.9.1

Junta tudo o que mudou desde a 0.7.0, a última versão publicada. A 0.7.1 e a 0.9.0 não chegaram a ser publicadas. O número 0.8.0 ficou com a branch que troca os subcharts da Bitnami por templates próprios, ainda não integrada.

### Imagens padrão

| | 0.7.0 | 0.9.1 |
|---|---|---|
| `appVersion` (tag do django e do celery) | 5.0.1 | 5.0.3 |
| GeoServer e `geoserver_data` | `2.27.5-latest` | `2.28.6-latest` |
| nginx | `1.28.0-v1` | `1.31.2-latest` (a do docker-compose do GeoNode 5.0.3) |
| Redis, memcached e PostgreSQL embutidos | `bitnami/redis:latest`, `bitnamilegacy/memcached:latest`, `bitnamilegacy/postgresql:17.6.0` | `bitnamilegacy/redis:7.4.3-debian-12-r0`, `bitnamilegacy/memcached:1.6.39-debian-12-r1`, `bitnamilegacy/postgresql:15.10.0-debian-12-r2` (Redis 7 e PostgreSQL 15, como no docker-compose do GeoNode 5.0.3; últimos builds publicados dessas versões) |
| init containers e `helm test` | `busybox:latest` | `docker.io/library/busybox:1.37` (`utilityImage`) |

### Quebram compatibilidade (upgrade a partir da 0.7.0)

- **Valores obrigatórios.** O render falha, com uma mensagem que diz o campo, quando falta qualquer um destes:
  - `configs.geoserver.admin.password`, que deixou de herdar `configs.admin.password`;
  - `configs.postgres.db.password` e `geoDb.password`, ou `configs.postgres.existingSecret`;
  - `redis.auth.password` com o Redis embutido;
  - `postgresql.auth.postgresPassword` com o PostgreSQL embutido;
  - `configs.languageCode`;
  - `services.nginx.config.resolver`.

  Para manter uma instalação existente, ponha em `configs.geoserver.admin.password` a senha atual do admin do GeoServer.
- **Regras das senhas:**
  - as senhas do banco e do admin do GeoServer só aceitam letras, dígitos e `@ % + , . / : = _ -`;
  - a senha do Redis não aceita caracteres especiais de URL;
  - a senha antiga do default do Redis (`123456`) é recusada;
  - pelo `values.schema.json`, senhas só com dígitos precisam ir entre aspas.
- **nginx:**
  - o Service passou de `geonode` para `<release>-geonode-nginx`, e o Ingress acompanha;
  - o label `app.kubernetes.io/instance` passou a ser o nome do release. Como o seletor de um Deployment é imutável, o `helm upgrade` comum falha. Antes do primeiro upgrade, rode `kubectl delete deploy <release>-geonode-nginx --cascade=orphan` (veja "Upgrade" no README).
- **NetworkPolicy ligada por padrão** (`networkPolicy.enabled: true`):
  - os pods do release só aceitam conexões entre si, e o nginx também do controlador de ingress;
  - Redis, memcached e PostgreSQL embutidos aceitam só os pods do release;
  - clientes de outros namespaces que chamavam django, GeoServer ou Redis direto deixam de alcançá-los.
- **Backup:**
  - no modo geonode-project, os backups vão para `<mountPath>/<pacote do projeto>`;
  - o CronJob passou a se chamar `<fullname>-backup`;
  - a retenção vem ligada: mantém os 3 mais novos e apaga os com mais de 30 dias;
  - `concurrencyPolicy` passou a `Forbid`;
  - `layernameFilter` e `layernameExcludeFilter` viraram `datasetNameFilter` e `datasetNameExcludeFilter`.
- **PostgreSQL embutido na versão 15, no lugar da 17.** É a versão do docker-compose do GeoNode 5.0.3 e a do `pg_dump` da imagem `geonode/geonode:5.0.x`. Com a 17, o backup saía sem os dados vetoriais. O PostgreSQL não abre um data dir de versão mais nova. Por isso, num upgrade com o PostgreSQL embutido, mantenha a 17 com `postgresql.image.tag: 17.6.0-debian-12-r4` e use uma imagem do django com `pg_dump` 17, ou migre os dados com dump e restore.
- **Redis embutido na versão 7, no lugar da `latest` (8.x).** Se o Redis não subir num upgrade por causa do formato dos arquivos de persistência, apague o PVC do Redis, que só guarda filas e resultados do Celery, ou fixe a tag antiga em `redis.image.tag`.
- **PostgreSQL embutido:** o script de inicialização virou um Secret com um `.sql` idempotente (`postgresql.primary.initdb.scriptsSecret`). O render recusa `scriptsConfigMap` e `extraEnvVarsSecret`.
- **Celery com broker externo:** as URLs saíram do ConfigMap e foram para um Secret (`configs.celery.brokerURL` e `resultBackend`, ou `configs.celery.existingSecret`).
- **Secrets:** usuários, hosts, portas, nomes e parâmetros do banco saíram dos Secrets e foram para o ConfigMap. As senhas entram codificadas (`%XX`) em `DATABASE_URL` e `GEODATABASE_URL`.
- **uWSGI:** `services.django.uwsgi.override`, que trocava o `uwsgi.ini` da imagem por um arquivo fixo do template, foi substituído por `configs.uwsgi.config`, um mapa de opções passado ao uWSGI num segundo `--ini`, por cima do arquivo da imagem. O render falha se `services.django.uwsgi` ainda estiver nos values.
- **Settings do Django:** `configs.django.settings.override` saiu. O `local_settings.py` passou a ser um complemento do settings do pacote: importa `<projeto>.settings` no modo geonode-project (antes importava sempre `geonode.settings`, o que descartava o settings do projeto) e é ativado por `configs.django.settings.content`. O render falha com `override: true`; `override: false` é ignorado.
- **Log do Celery:** `configs.celery.log.file` e `configs.celery.beat.logFile` passaram de `/var/log/celery.log` e `/var/log/celery_beat.log` para `/dev/stdout`: o log do worker, do harvester e do beat aparece no `kubectl logs` e não cresce mais num arquivo dentro do container. Para voltar aos arquivos, defina os caminhos antigos nos values. O `examples/values-opengeosgb.yaml` deixou de definir `/var/log/geonode/celery*.log` e usa o padrão.
- **Removidos:**
  - suporte ao django-haystack (`configs.haystack`);
  - bloco `rabbitmq`;
  - variáveis de monitoring;
  - `GEONODE_INSTANCE_NAME`.
- **Reinício no primeiro upgrade:** todos os pods reiniciam uma vez, porque ganham as anotações de checksum.

### Novidades

- **Papéis do Celery em Deployments separados** (`services.celery.splitRoles.enabled`, desligado por padrão; as opções do modo ficam dentro de `splitRoles`): o beat vai para `<fullname>-celery-beat`, com uma réplica fixa, e o harvester para `<fullname>-celery-harvester`. O `<fullname>-celery` fica só com o worker, que pode usar `RollingUpdate` e HPA. Cada pod roda um processo só e recebe o SIGTERM, com `services.celery.splitRoles.terminationGracePeriodSeconds` (300 s) para terminar as tarefas. Exige uma imagem cujo `celery-cmd` leia `CELERY__ROLE` (opengeosgb 1.0.2 ou mais nova). O `examples/values-opengeosgb.yaml` passou a usar a `opengeosgb-geonode:1.0.2`. Veja [Papéis do Celery](README.md#papéis-do-celery).
- **Dois modos:** `configs.geonodeProject` (GeoNode oficial ou projeto derivado do geonode-project), com `services.geoserver.dataInit` para imagens que já trazem o data dir.
- **Secrets externos:**
  - `configs.existingSecret` para o Secret principal;
  - `configs.postgres.existingSecret` para o banco;
  - `configs.celery.existingSecret` para o broker.
- **HTTPS:** `configs.externalProxy.forwardScheme` gera `PUBLIC_SCHEME`, `EXTERNAL_PROXY_ENABLED` e cookies `Secure` quando o esquema público é https.
- **Ambiente e pods:**
  - `configs.extraEnv` e `services.<componente>.extraEnv`;
  - `strategy` e `podAnnotations` por componente;
  - checksums do ConfigMap e dos Secrets do chart.
- **`configs.uwsgi.config`:** opções do uWSGI do django (workers, `reload-on-rss`, `harakiri`...), aplicadas por cima do `uwsgi.ini` da imagem, nos dois modos. O padrão `logto: /dev/stdout` manda o log do uWSGI e do Django para o `kubectl logs`: o `uwsgi.ini` da imagem oficial e do geonode-project gravava num arquivo dentro do container. O render recusa opções `cron` e `processes` sem `cheaper` e `cheaper-initial`.
- **Complemento de settings de outras fontes:** `configs.django.settings.useSecret` guarda o `content` num Secret; `existingConfigMap` e `existingSecret` (com `existingKey`) usam um objeto feito fora do chart. O ConfigMap e o Secret gerados entram no checksum dos pods.
- **`examples/resources.yaml`:** workers do uWSGI limitados (`configs.uwsgi.config` com 12 workers e `reload-on-rss: 512`), com números medidos no minikube, e request de CPU do django em 1.
- **`services.nginx.bootHostAlias`:** evita a espera de ~2m20s no boot do django e do celery e o crash loop do celery.
- **`securityContext`:**
  - os containers utilitários atendem ao PSA `restricted`;
  - `global.compatibility.openshift.adaptSecurityContext` adapta esses containers à SCC do OpenShift.
- **Backup e restore:**
  - retenção dos backups (`configs.backupRestore.retention`);
  - lista de fixtures do GeoNode 5;
  - filtros do GeoServer no `settings.ini`;
  - contorno do lock do GeoWebCache (`geoserverLockWorkaround`);
  - `restore.sh` montado no pod do django;
  - `services.geoserver.parallelDataDirLoader`, desligado por padrão para o restore do catálogo não travar.
- **`values.schema.json`** com os valores mínimos, usado pelo formulário do console do OpenShift.
- **Validações no render:**
  - `configs.languageCode` no GeoNode oficial com o cliente MapStore;
  - HPA sem `requests` do recurso usado como meta.
- **`helm test`:** um pod por verificação (django e GeoServer pelo Service do nginx, e o endereço público opcional), com `tests.timeout`.
- **`resources`:**
  - definidos para Redis, memcached e PostgreSQL embutidos, no lugar do preset "nano" da Bitnami;
  - `utilityImage.resources` e `configs.backupRestore.resources`.
- **Exemplos e documentação:**
  - `examples/resources.yaml`, com valores para homologação e produção e o heap do GeoServer proporcional ao limite do container;
  - `startupProbe` no django e no GeoServer, e timeout na liveness do celery;
  - `configs.catalogue.defaultFormat` para o formato de metadados do catálogo;
  - README do chart, NOTES depois do install e exemplos de instalação em `examples/`.

### Correções

- **Celery com `splitRoles.enabled: false`:** o render falha com `services.celery.replicaCount` maior que 1 ou `services.celery.autoscaling.enabled`, que antes subiam um Celery Beat por pod e duplicavam as tarefas periódicas.
- **statedb do Celery fora do PVC:** o padrão de `configs.celery.stateDB` passou de `/mnt/volumes/statics/worker@%h.state` para `/var/lib/celery/worker@%h.state`, num `emptyDir` (`celery-state`, 64Mi) de cada pod do celery. O `%h` é o nome do pod, que muda a cada novo pod: no PVC, cada restart do pod, rollout ou réplica do HPA deixava um arquivo órfão, que nenhum pod novo reabria. No `emptyDir`, o arquivo sobrevive ao restart do container (mesmo nome de pod) e some com o pod. Os arquivos antigos ficam no volume statics: apague-os uma vez depois do upgrade (veja o README). O `celerybeat-schedule` continua no statics.
- **Beat da imagem oficial:** o ConfigMap passa a ter também `CELERY__BEAT_SCHEDULE` e `CELERY__BEAT_DB`, os nomes que o `celery-cmd` oficial lê. Antes, `configs.celery.beat.scheduler` e `scheduleFile` só valiam com o `celery-cmd` do opengeosgb.
- **`PRINT_BASE_URL`:** o padrão usava `{geoserver_ui}`, que nada troca, e a impressão de mapas não funcionava. Agora é `{siteurl}`, trocado pela URL pública. Values com `{geoserver_ui}` recebem a mesma troca.
- **`helm test`:** o teste antigo sempre falhava, porque o `wget` gravava em `/` sem permissão.
- **Pods do Job de backup:** tinham os labels do django e entravam no seletor do Service dele.
- **Label de versão do nginx:** não saía.
- **`LANGUAGE_CODE` e `LANGUAGES`:** saem entre aspas, e um código como `no` não vira booleano.
- **Pacote:** o `.helmignore` passou a excluir `values.*.yaml` e `manifest.yml`, para que values com senhas não entrem no pacote.
- **Nome do init container do nginx:** `wait-for-geoserevr` virou `wait-for-geoserver`.
- **Backup incompleto passava como sucesso.** Quando o `pg_dump` falhava numa tabela, por exemplo com servidor PostgreSQL mais novo que o `pg_dump` da imagem, o GeoNode só registrava `DUMP FAILED FOR TABLE` e terminava com "Backup Finished". O Job agora falha, lista as tabelas e não roda a retenção. O arquivo incompleto fica no volume.

## 0.7.0

- GeoNode 5.0.1.
- Redis no lugar do RabbitMQ como broker do Celery.
- Variáveis exclusivas do GeoNode 5.

## 0.5.1

- GeoNode 4.4.4.
