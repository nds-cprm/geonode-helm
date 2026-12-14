# Chart Helm do GeoNode

Instala o [GeoNode](https://geonode.org/) 5.x no Kubernetes ou no OpenShift. Os componentes são django (uWSGI), celery, GeoServer e nginx, com Redis, memcached e PostgreSQL/PostGIS opcionais, vindos de subcharts da Bitnami.

O mesmo chart atende a dois modos:

- **GeoNode oficial**, com as imagens `docker.io/geonode/*`;
- **projeto derivado do [geonode-project](https://github.com/GeoNode/geonode-project)**, como o opengeosgb, com as imagens do próprio projeto.

A referência completa das chaves é o [`values.yaml`](values.yaml), que tem um comentário em cada opção que não é óbvia. Este README explica as decisões e os cuidados que o values não mostra. As mudanças de cada versão, inclusive as que quebram compatibilidade, estão no [CHANGELOG](CHANGELOG.md).

## Requisitos

- **Helm 3.**
- **Cluster:** Kubernetes ou OpenShift 4. Foi testado no minikube (Kubernetes 1.32) e no OpenShift Local.
- **GeoNode 5.x.** O GeoNode 4.4 não é suportado.
- **Ingress Controller**, ou o router do OpenShift, que cria uma Route a partir do Ingress.
- **Volumes `ReadWriteMany`** para os PVCs compartilhados entre pods (statics, data, data dir do GeoServer, backups e `/tmp`). Com um só nó, `ReadWriteOnce` também funciona.
- **Pod Security:** as imagens oficiais rodam como root (veja [Segurança](#segurança)).

## Instalação rápida

O diretório [`examples/`](../../examples/) do repositório monta uma instalação de laboratório com três arquivos: o modo, a plataforma (minikube, OpenShift Local ou Rancher Desktop) e as senhas, geradas por um script. O passo a passo está no [README dos exemplos](../../examples/README.md).

```sh
sh examples/gerar-segredos.sh                       # cria values.segredos.yaml
helm install geonode ./helm/geonode -n geonode \
  -f examples/values-opengeosgb.yaml \
  -f examples/platforms/minikube.yaml \
  -f values.segredos.yaml \
  --set ingress.hostname=geonode.$(minikube ip).nip.io
helm test geonode -n geonode
```

Na primeira subida, o django migra o banco e o GeoServer prepara o data dir. Isso leva de 3 a 10 minutos.

## Os dois modos

| | GeoNode oficial | Projeto geonode-project (ex.: opengeosgb) |
|---|---|---|
| `configs.geonodeProject.isGeoNodeProject` | `false` | `true` |
| `configs.geonodeProject.name` | `geonode` | nome do pacote Python do projeto (ex.: `opengeosgb`) |
| Diretório da aplicação | `/usr/src/geonode` | `/usr/src/project` |
| Imagens | `docker.io/geonode/geonode`, `nginx`, `geoserver` e `geoserver_data` | as do projeto (`services.*.image`) |
| Usuário | root: no OpenShift exige a SCC `anyuid`, e no Kubernetes, PSA `baseline` | as imagens do opengeosgb rodam sem root, com UID aleatório e GID 0 |
| Data dir do GeoServer | copiado da imagem `geoserver_data` por um init container (`services.geoserver.dataInit.enabled: true`) | a imagem do opengeosgb prepara o próprio data dir (`dataInit.enabled: false`) |
| Idiomas | restritos aos do cliente MapStore (veja [Idiomas](#idiomas)) | o projeto define `LANGUAGES` |

Num projeto derivado, confira também:
- **`configs.celery.app`:** o módulo Celery do projeto;
- **logs:** `configs.celery.log.file` e `configs.celery.beat.logFile` vêm com `/dev/stdout`, que funciona também sem root. Troque só se o projeto precisar de arquivo, numa pasta gravável pelo usuário da imagem;
- **backup:** a lista de apps em `configs.backupRestore.config.fixtures.apps`, que precisa incluir os apps do projeto.

O [`values-opengeosgb.yaml`](../../examples/values-opengeosgb.yaml) serve de modelo.

## Valores obrigatórios

O `values.schema.json` exige o mínimo, e os templates conferem o resto no render, com mensagens que dizem o campo. O console do OpenShift monta o formulário de instalação a partir desse schema. Os valores obrigatórios são:

- **Endereço público:** `ingress.hostname`. Sem ele, o chart usa `<release>.<namespace>.<configs.domain>`.
- **DNS do nginx:** `services.nginx.config.resolver`, o IP do Service de DNS do cluster. O comando para descobrir está em cada arquivo de `examples/platforms/`.
- **Django:** `configs.django.secretKey`.
- **Admins:** `configs.admin.password` (GeoNode) e `configs.geoserver.admin.password` (GeoServer).
- **OAuth2:** `configs.oAuth2.apiKey`, `clientId` e `secret`.
- **Banco:** `configs.postgres.db.password` e `geoDb.password`, mais `postgresql.auth.postgresPassword` com o PostgreSQL embutido.
- **Redis:** `redis.auth.password`, com o Redis embutido.

Em vez de pôr as senhas nos values, use Secrets criados fora do chart:

| Secret | Chave do values | Conteúdo |
|---|---|---|
| principal | `configs.existingSecret` | `SECRET_KEY`, `ADMIN_PASSWORD`, `GEOSERVER_ADMIN_PASSWORD`, `OAUTH2_*` e as chaves de API opcionais |
| banco | `configs.postgres.existingSecret` | `GEONODE_DATABASE_PASSWORD`, `GEONODE_GEODATABASE_PASSWORD`, `DATABASE_URL` e `GEODATABASE_URL` |
| broker | `configs.celery.existingSecret` | `BROKER_URL` e `CELERY_RESULT_BACKEND` (só com `redis.enabled: false`) |
| Redis embutido | `redis.auth.existingSecret` | a senha, na chave de `redis.auth.existingSecretPasswordKey` |

### Regras das senhas

- **Banco, admin do GeoServer e Redis:** só letras, dígitos e `@ % + , . / : = _ -`. O entrypoint das imagens passa essas senhas pelo shell sem aspas, então outros caracteres quebram a subida. O render recusa os valores fora da regra.
- **Redis:** também sem caracteres especiais de URL (`@ : / ? # % [ ]` e espaço), porque a senha entra na URL do broker do Celery. A senha `123456`, antigo default público do chart, é recusada.
- **Senhas só com dígitos:** escreva entre aspas (`password: "123456"`). Sem aspas, o YAML lê um número e o schema recusa.
- **Senhas de admin:** só valem na primeira subida, com banco e data dir vazios. Depois disso, troque no GeoNode (páginas de admin ou `manage.py changepassword`) e no GeoServer (interface web ou REST), e só então nos values. Se você trocar só nos values, o GeoNode passa a receber 401 do GeoServer.
- **Senha em `existingSecret`:** fica fora do checksum dos pods. Depois de trocá-la, rode `kubectl rollout restart` nos deployments. Senhas que estão nos values reiniciam os pods sozinhas.

## Chaves principais

| Chave | Para quê |
|---|---|
| `configs.geonodeProject` | modo do chart (veja [Os dois modos](#os-dois-modos)) |
| `configs.externalProxy` | TLS terminado fora do chart, num proxy ou load balancer à frente do Ingress ou da Route. `proto` define o esquema público. Veja [HTTPS](#https-e-proxy-externo) |
| `configs.externalProxy.forwardScheme` | faz o nginx repassar o esquema público ao Django (`PUBLIC_SCHEME` e `EXTERNAL_PROXY_ENABLED`) |
| `ingress.className`, `ingress.annotations`, `ingress.tlsSecretName` | Ingress. No ingress-nginx, as anotações de tamanho de corpo e de timeout são necessárias para os uploads (veja `examples/platforms/minikube.yaml`) |
| `configs.extraEnv` | variáveis a mais no ConfigMap comum a todos os componentes |
| `services.<componente>.extraEnv` | variáveis de um componente, por cima do ConfigMap |
| `services.<componente>.image` | imagens. A tag do django e do celery vem do `appVersion` do chart quando vazia |
| `services.<componente>.strategy` | estratégia de atualização. nginx: `RollingUpdate`. django, celery e GeoServer: `Recreate` (veja [Escala](#escala-e-hpa)) |
| `services.celery.splitRoles` | `enabled` põe beat, worker e harvester em Deployments separados (veja [Papéis do Celery](#papéis-do-celery)) |
| `services.nginx.bootHostAlias` | faz `geonode` e `nginx` resolverem para 127.0.0.1 nos pods do django e do celery. O `invoke update` das imagens procura esses nomes em laço; sem o alias, cada pod espera ~2m20s no boot e o celery entra em crash loop |
| `services.geoserver.dataInit.enabled` | copia o data dir da imagem `geoserver_data` para o volume vazio |
| `services.geoserver.parallelDataDirLoader` | carregador paralelo do data dir. Desligado por padrão, porque trava o restore do catálogo no plugin backup-restore 2.27/2.28 |
| `configs.geoserver.javaOpts` | `JAVA_OPTS` inteiro do GeoServer. `{siteurl}` vira a URL pública (veja [Impressão](#impressão-de-mapas)) |
| `configs.uwsgi.config` | opções do uWSGI do django, por cima do `uwsgi.ini` da imagem. O padrão manda o log para a saída do container (veja [Workers do uWSGI](#workers-do-uwsgi)) |
| `configs.django.settings` | `local_settings.py` opcional, complemento do settings da imagem: inline (`content`, num ConfigMap ou, com `useSecret`, num Secret) ou de um ConfigMap/Secret existente (veja [Complemento de settings](#complemento-de-settings)) |
| `configs.backupRestore` | backup agendado e restore (veja [Backup e restore](#backup-e-restore)) |
| `volumes.<volume>` | tamanho, StorageClass, `volumeName` e `keep` de cada PVC (veja [Volumes](#volumes)) |
| `networkPolicy` | NetworkPolicies, ligadas por padrão (veja [Segurança](#segurança)) |
| `tests` | `helm test` |
| `utilityImage` | imagem (busybox) dos init containers `wait-for-*` e dos pods de teste, com o `securityContext` e os `resources` deles |
| `global.compatibility.openshift.adaptSecurityContext` | `auto` tira `runAsUser`, `runAsGroup` e `fsGroup` dos containers utilitários e dos subcharts no OpenShift, para a SCC atribuir o UID. Use `force` com `helm template` para OpenShift |
| `redis.enabled`, `memcached.enabled`, `postgresql.enabled` | subcharts. Em produção, prefira PostgreSQL externo (`postgresql.enabled: false` e `configs.postgres.host`) |

## HTTPS e proxy externo

O esquema público (`http` ou `https`) vem de `configs.externalProxy.proto`, quando `externalProxy.enabled`. Sem proxy externo, é `https` se houver `ingress.tlsSecretName`, e `http` nos demais casos. Com esse esquema, o chart monta `SITEURL`, as URLs públicas do GeoServer e o `PRINT_BASE_URL`.

**Links `http://` atrás de TLS com o nginx oficial:** o Django só sabe que a requisição veio por HTTPS se o nginx repassar o esquema. A imagem oficial `geonode/nginx` não repassa, e o Django gera links absolutos com `http://`, por exemplo na paginação da API. A combinação testada que resolve é usar a imagem `ghcr.io/nds-cprm/opengeosgb-nginx` também no modo oficial, com `forwardScheme: true`. Ela atende nas portas 8080 e 8443:

```yaml
services:
  nginx:
    image:
      repository: ghcr.io/nds-cprm/opengeosgb-nginx
      tag: "1.31.10"
    config:
      ports: {http: 8080, https: 8443}
```

## Complemento de settings

O `configs.django.settings` acrescenta um `local_settings.py` ao settings da imagem, para o que não tem variável de ambiente. O chart monta o arquivo ao lado do `settings.py` do pacote (`/usr/src/geonode/geonode/` ou `/usr/src/project/<projeto>/`) no django, no celery e no CronJob de backup, e troca o `DJANGO_SETTINGS_MODULE` para `<pacote>.local_settings`. O arquivo importa primeiro o settings do pacote (`geonode.settings` ou `<projeto>.settings`), então enxerga tudo o que já foi definido e tem a palavra final.

```yaml
configs:
  django:
    settings:
      content: |
        LANGUAGES = (("en-us", "English"), ("pt-br", "Português"))
        INSTALLED_APPS += ("meu_app",)
```

- **`content`:** código Python. O chart acrescenta a linha `from <pacote>.settings import *` antes dele e o guarda num ConfigMap, ou num Secret com `useSecret: true`, quando houver credenciais. Mudar o conteúdo reinicia os pods.
- **`existingConfigMap` ou `existingSecret`:** um objeto feito fora do chart, com o arquivo inteiro, inclusive a linha do import. A chave é `existingKey` (padrão `local_settings.py`). Os pods não reiniciam quando ele muda: use `kubectl rollout restart`.
- Só uma das três fontes por vez; o render falha com mais de uma.
- **Projeto derivado:** o `settings.py` do projeto não pode importar o `local_settings` (como faz o template do geonode-project 5.0.x), senão o import fica circular e o django não sobe. A imagem `opengeosgb-geonode:1.0.0` ainda tem esse import; a partir da 1.0.1, o settings é unificado.

## Idiomas

No GeoNode oficial com o cliente MapStore (`configs.gisClient.layerPreviewLibrary: mapstore`), o `settings.py` do GeoNode só mantém os idiomas do MapStore: `de-de`, `en-us`, `es-es`, `fr-fr` e `it-it`. Os outros códigos de `configs.languages` são descartados sem aviso. Se o `configs.languageCode` ficar de fora, o Django não sobe (`translation.E004`), e por isso o render falha com a lista de códigos válidos.

O modo geonode-project não é conferido, porque o projeto pode redefinir `LANGUAGES`. Com um [complemento de settings](#complemento-de-settings), também não. Para usar `pt-br` no GeoNode oficial, é preciso redefinir `LANGUAGES` no complemento.

## Impressão de mapas

O módulo de impressão do GeoServer usa a propriedade `PRINT_BASE_URL` para montar as URLs que o navegador chama (`/geoserver/pdf/info.json`, `create.json`). Por isso, ela precisa ser a URL pública. No `configs.geoserver.javaOpts`, use `-DPRINT_BASE_URL={siteurl}/geoserver/pdf`: o chart troca `{siteurl}` por `<esquema>://<hostname>`.

Algumas versões da documentação do GeoNode mostram `{geoserver_ui}`, que nenhum script troca. O chart troca esse placeholder também, pelo mesmo valor.

Como o `javaOpts` substitui todo o `JAVA_OPTS` da imagem, um `javaOpts` próprio precisa repetir as demais opções.

## Recursos

O django, o celery, o GeoServer e o nginx vêm com `resources: {}`, o que deixa os pods BestEffort e basta em laboratório. Já vêm com `resources` definidos:
- os init containers e os pods de teste (`utilityImage.resources`);
- Redis, memcached e PostgreSQL embutidos, no lugar do preset "nano" da Bitnami.

Em homologação e produção, comece pelo [`examples/resources.yaml`](../../examples/resources.yaml) e ajuste com medições (`kubectl top pods`). Ele traz requests e limites para cada componente e para o backup (`configs.backupRestore.resources`). Também traz o heap do GeoServer proporcional ao limite do container:

```yaml
configs:
  geoserver:
    javaOpts: >-
      -XX:InitialRAMPercentage=70 -XX:MaxRAMPercentage=70
      ...as demais opções do default, sem -Xms e -Xmx...
```

Com a imagem do GeoServer 2.28 (JDK 17), um limite de 6Gi dá 4,2 GiB de heap, e um de 8Gi dá 5,6 GiB. Cuidados:
- **Tire o `-Xms` e o `-Xmx`.** Se ficarem, eles valem e o percentual é ignorado.
- **Defina `limits.memory`.** Sem limite, o heap é calculado sobre a memória do nó.
- **Não deixe o `-Xmx` igual ao limite.** O default `-Xmx4G` com limite de 4Gi mata o container (OOMKill) quando o heap enche, porque a JVM também usa memória fora do heap.

Num namespace com `ResourceQuota` de CPU ou memória, todo container precisa de `resources`, inclusive o backup.

### Workers do uWSGI

O chart passa um segundo `--ini` ao uWSGI do django, gerado de `configs.uwsgi.config`: cada chave vira uma linha `opção = valor` por cima do `uwsgi.ini` da imagem, e uma lista vira uma linha por item. O padrão é só `logto: /dev/stdout`, para o log do uWSGI e do Django sair no `kubectl logs` (a imagem oficial grava em `/var/log/geonode.log`).

A imagem vem com 8 a 128 workers, 16 na partida e `reload-on-rss = 2048`. Em homologação e produção, limite os workers junto com a memória do pod:

```yaml
configs:
  uwsgi:
    config:
      processes: 12        # máximo de workers
      cheaper: 2           # mínimo
      cheaper-initial: 4   # na partida
      cheaper-step: 2      # criados de cada vez
      reload-on-rss: 512   # MiB; reinicia o worker que passar disso
```

- **Consumo medido** no minikube, com GeoNode 5.0.3 e opengeosgb 1.0.0 (os mesmos números): 0,7 GiB parado; cada worker ocupado soma ~0,16 GiB (RSS de ~250 MiB, dos quais ~100 MiB compartilhados); 16 workers sob carga, ~3 GiB. Para o limite de memória, conte 0,7 GiB + `processes` × (`reload-on-rss` − 100 MiB).
- **CPU satura antes da memória:** ~0,3 core por worker ocupado. Mais de 2 a 3 workers por core disponível só aumenta a latência.
- **Validações no render:** `processes` exige `cheaper` e `cheaper-initial` (o uWSGI recusa subir com os da imagem), com `cheaper` menor que `processes`; `logto` vazio e o alias `workers` são recusados; opções de cron são recusadas, porque agendamentos ficam em CronJobs.
- **Crons da imagem:** o segundo `--ini` não desliga os `cron =` do `uwsgi.ini` da imagem. A `opengeosgb-geonode:1.0.0` ainda traz os crons de limpeza de backup com bug; a partir da 1.0.1, a imagem vem sem eles.

## Escala e HPA

O chart tem HPA para os quatro componentes (`services.<componente>.autoscaling`). O render falha quando o HPA usa CPU ou memória como meta e o componente não tem `requests` (ou `limits`) desse recurso. Antes de ligar, considere:

- **nginx:** sem estado, pode ter várias réplicas.
- **django:** o entrypoint roda as migrations no boot. Ele também regrava o `/tmp/.override_env` compartilhado. Por isso a estratégia é `Recreate` e duas versões não devem rodar juntas. Várias réplicas não foram testadas.
- **celery:** veja [Papéis do Celery](#papéis-do-celery). Com `services.celery.splitRoles.enabled: false` (padrão), o render recusa mais de uma réplica ou o HPA.
- **GeoServer:** as réplicas dividem o mesmo data dir sem clustering. Só use HPA com um data dir preparado para mais de uma instância.

### Papéis do Celery

O `celery-cmd` das imagens sobe três processos: o Celery Beat (agenda as tarefas periódicas), o worker comum (todas as filas, exceto `harvesting`) e o worker de harvesting. Com `services.celery.splitRoles.enabled`:

| | `false` (padrão) | `true` |
|---|---|---|
| Deployments | `<fullname>-celery`, com os três processos | `<fullname>-celery-beat` (1 réplica fixa, `Recreate`), `<fullname>-celery` (worker) e `<fullname>-celery-harvester` (`services.celery.splitRoles.harvester.enabled`) |
| Réplicas e HPA | 1, sem HPA (o render falha); cada pod teria o próprio beat e as tarefas periódicas rodariam em dobro | worker e harvester escalam à parte (`services.celery.autoscaling` e `services.celery.splitRoles.harvester.autoscaling`); o beat nunca |
| Estratégia | `Recreate` | worker: `services.celery.strategy` (pode ser `RollingUpdate`); harvester: `RollingUpdate` |
| Desligamento | o SIGTERM não chega aos workers no `celery-cmd` oficial; as tarefas em andamento morrem no fim do prazo padrão (30 s) | cada pod tem um processo só, que recebe o SIGTERM e termina as tarefas em andamento até `services.celery.splitRoles.terminationGracePeriodSeconds` (300 s) |
| Imagem | qualquer uma | precisa de um `celery-cmd` que leia `CELERY__ROLE` (`all`, `beat`, `worker`, `harvester`), como o do opengeosgb a partir da 1.0.2. O `celery-cmd` oficial ignora a variável e subiria um beat em cada pod |

- **Recursos:** `services.celery.resources` vale para o worker; o beat usa `services.celery.splitRoles.beat.resources` e o harvester `services.celery.splitRoles.harvester.resources`. As demais chaves de `splitRoles` só valem com `enabled: true`. Imagem, `securityContext` e `extraEnv` são os de `services.celery` nos três.
- **Posicionamento:** `nodeSelector`, `tolerations` e `affinity` de `splitRoles.beat` e `splitRoles.harvester` valem para o respectivo Deployment; os de `services.celery` valem só para o `<fullname>-celery` (o worker, ou o pod único com `splitRoles` desligado). Nada é herdado: para repetir os mesmos valores nos três, use âncoras do YAML (`&celeryNodes` e `*celeryNodes`).
- **Liveness:** worker e harvester respondem ao `celery inspect ping` com o próprio nome (`configs.celery.worker.name` e `configs.celery.harvester.name`). O beat não tem liveness: se o processo cair, o container reinicia.
- **statedb:** o estado do worker (`configs.celery.stateDB`, ids de tarefas revogadas) fica em `/var/lib/celery`, um `emptyDir` de cada pod: sobrevive ao restart do container e some com o pod. Antes ficava no volume statics, com um arquivo por nome de pod. Depois do upgrade, apague uma vez os arquivos que sobraram: `kubectl exec deploy/<fullname>-celery -- sh -c 'ls -l /mnt/volumes/statics/worker@*.state*'` para conferir, e o mesmo com `rm -f` para apagar.
- **Beat:** o schedule continua em `configs.celery.beat.scheduleFile` (volume statics). O Python das imagens grava o arquivo com `dbm.ndbm`, que não tem `sync()`: o schedule só vai para o disco quando o beat fecha num desligamento limpo. Com `splitRoles`, ou com um `celery-cmd` que repasse o SIGTERM, isso acontece em todo rollout; com o `celery-cmd` oficial, o beat morre por SIGKILL e o arquivo nunca é atualizado e o pod do beat roda sem pidfile, porque o `/tmp` pode ser compartilhado com outros pods.
- **Upgrade:** ao ligar, o Deployment `<fullname>-celery` (mesmo seletor) passa a rodar só o worker, e os outros dois são criados. Durante a troca, com `RollingUpdate`, o pod antigo (com beat) e o beat novo podem coexistir por alguns segundos.

## Segurança

### Pod Security e OpenShift

As imagens oficiais do GeoNode rodam como root e não funcionam com UID aleatório. Testado: o entrypoint do django, o do GeoServer e o do nginx param com `Permission denied`. Por isso:

- **No OpenShift:** dê a SCC `anyuid` à ServiceAccount do release (`oc adm policy add-scc-to-user anyuid -z <release> -n <namespace>`).
- **No Kubernetes:** o namespace precisa de PSA `baseline` ou mais permissivo.

As imagens do opengeosgb rodam sem root. No OpenShift, sobem na SCC `restricted-v2` sem nenhum ajuste. Num Kubernetes com PSA `restricted`, é preciso declarar o `securityContext` de cada componente. Um ponto de partida (o UID pode ser qualquer um, com GID 0):

```yaml
services:
  django:   # repita em celery, geoserver e nginx
    podSecurityContext:
      runAsUser: 1000
      runAsGroup: 0
      fsGroup: 0
      runAsNonRoot: true
      seccompProfile:
        type: RuntimeDefault
    securityContext:
      allowPrivilegeEscalation: false
      runAsNonRoot: true
      capabilities:
        drop: ["ALL"]
```

Os containers utilitários (`utilityImage.securityContext`) já atendem ao PSA `restricted`. Os subcharts da Bitnami também, com o default deles. O bloco acima segue as regras do PSA `restricted`, mas não foi testado num namespace com `enforce: restricted`.

### NetworkPolicy

Com `networkPolicy.enabled: true`, o padrão, o chart cria duas políticas, só de entrada:
- **pods do release:** só aceitam conexões entre si;
- **nginx:** aceita também o controlador de ingress, nas portas HTTP e HTTPS.

A origem do controlador vem de `networkPolicy.ingressFrom`:
- **vazio no OpenShift:** o chart libera os namespaces do router (labels `policy-group.network.openshift.io/ingress` e `host-network`);
- **vazio fora do OpenShift:** o nginx aceita qualquer namespace;
- **preenchido:** o nginx aceita só a origem informada. Exemplos para o ingress-nginx e o Traefik estão no `values.yaml`.

Redis, memcached e PostgreSQL embutidos aceitam só os pods do release, que têm o label `org.geonode/network: <release>-<namespace>`. Isso vale mesmo com `networkPolicy.enabled: false`.

Consequências:
- **Clientes de fora do release ficam bloqueados.** Uma DAG do Airflow ou um Prometheus em outro namespace que chame o django, o GeoServer ou o Redis direto, sem passar pelo nginx, deixa de alcançá-los. Esses clientes devem usar o endereço público ou o Service do nginx.
- **OpenShift com outro controlador:** se os namespaces do router não tiverem aqueles labels, informe a origem em `ingressFrom`. Sem isso, o site fica fora do ar.
- **Saída livre:** a saída dos pods não é restringida (banco externo, SMTP, LDAP, serviços remotos).
- **Aplicação das regras:** o CNI precisa aplicar NetworkPolicy. O CNI padrão do minikube não aplica.

## Volumes

Cada volume em `volumes` (statics, data, geoserverData, backupRestore, tmp) vira um PVC:

- **`storage.className`** escolhe a StorageClass, e **`storage.accessModes`** o modo de acesso (`ReadWriteMany` por padrão).
- **`volumeName`** liga o PVC a um PV criado fora do chart, por exemplo em NFS. O PVC pede o PV `<namespace>-<volumeName>`, porque o chart acrescenta o namespace.
  - Um PV estático só se liga se estiver `Available`. Depois que o PVC anterior é apagado, o PV fica `Released`: remova o `claimRef` dele.
  - Use `persistentVolumeReclaimPolicy: Retain` para não perder os dados.
- **`keep: true`** mantém o PVC no `helm uninstall`. Uma nova instalação com o mesmo release e namespace reaproveita o PVC.
- **NFS:** o `fsGroup` não muda o dono dos arquivos. Com as imagens sem root, os arquivos que já existem precisam ser graváveis pelo grupo 0.

## Backup e restore

O CronJob `<release>-geonode-backup` roda o `manage.py backup` do GeoNode: banco, catálogo e dados do GeoServer, e arquivos enviados. O arquivo gerado vai para `<volumes.backupRestore.mountPath>/<pacote do projeto>`.

- **Agenda:** `configs.backupRestore.suspend: true` (padrão) deixa o agendamento desligado; mude para `false` e ajuste o `schedule`. Para um backup avulso, crie um Job a partir do CronJob: `kubectl create job bk-$(date +%s) --from=cronjob/<release>-geonode-backup`.
- **Versão do PostgreSQL:** o backup usa o `pg_dump` da imagem do django, que recusa servidor de versão mais nova. A `geonode/geonode:5.0.x` traz o `pg_dump` 15, por isso o PostgreSQL embutido é o 15. Com um banco externo 16 ou mais novo, use uma imagem do django com `pg_dump` igual ou mais novo que o servidor, como as do opengeosgb, que trazem o 17.
- **Falha de dump:** se o dump de alguma tabela falha, o Job termina com erro e lista as tabelas no log, e a retenção não roda. O GeoNode sozinho só registraria `DUMP FAILED FOR TABLE` e terminaria com "Backup Finished". O arquivo incompleto fica no volume.
- **Retenção:** `retention` apaga, depois de cada backup bem-sucedido, os backups mais antigos que `days`, mantendo sempre os `keepLast` mais novos.
- **Apps:** `config.fixtures.apps` lista os apps Django salvos e restaurados. O restore apaga todas as tabelas do banco do GeoNode, então um app fora da lista perde os dados.
- **Lock do GeoServer:** `geoserverLockWorkaround` contorna um bug do plugin backup-restore do GeoServer 2.27/2.28. Sem ele, o lock do `gwc/geowebcache.xml` não é liberado e o backup seguinte falha.
- **Restore:** o `restore.sh` fica montado no pod do django:

  ```sh
  kubectl exec deploy/<release>-geonode-django -- sh /var/run/geonode/backup-restore/restore.sh <arquivo .zip>
  ```

  Ele roda o `manage.py restore` com o mesmo contorno, recria as camadas de tiles do GeoWebCache e atualiza os metadados dos datasets. `restore.timeout` limita o tempo do `manage.py restore`.

## `helm test`

O `helm test <release>` cria um pod por verificação. Os pods chamam o Service do nginx dentro do cluster, com o Host público:
- **`<release>-geonode-test-django`:** `/`, que passa pelo nginx e pelo django;
- **`<release>-geonode-test-geoserver`:** WMS `GetCapabilities`, que passa pelo nginx e pelo GeoServer;
- **`<release>-geonode-test-public`:** o endereço público (Ingress ou Route, DNS e proxy externo). É opcional, ligado por `tests.publicHostname: true`.

O `helm test` para no primeiro teste que falha, e os outros aparecem com o status da execução anterior. Confira o `Last Started` de cada um.

Logo depois de uma instalação, o acesso pelo Ingress pode responder 503 por alguns segundos, até o controlador receber o endpoint do nginx.

## Upgrade

Antes de um upgrade, leia as mudanças que quebram compatibilidade no [CHANGELOG](CHANGELOG.md).


- **Pods que reiniciam sozinhos:** os pods têm checksum do ConfigMap e dos Secrets do chart, então reiniciam quando esses valores mudam. Secrets externos (`existingSecret`) não entram no checksum.
- **Seletor do nginx, ao vir de versões antigas:** o label `app.kubernetes.io/instance` do nginx passou a ser o nome do release. Como o `spec.selector` de um Deployment é imutável, um `helm upgrade` comum falha e deixa o site em 503 (recupere com `helm rollback`). Antes do primeiro upgrade:

  ```sh
  kubectl delete deploy <release>-geonode-nginx --cascade=orphan   # os pods antigos continuam atendendo
  helm upgrade <release> ./helm/geonode ...
  # com o nginx novo pronto, apague o ReplicaSet antigo (kubectl get rs -l app.kubernetes.io/name=nginx)
  ```

- **Senhas de admin:** trocar nos values não muda a senha de uma instalação existente (veja [Regras das senhas](#regras-das-senhas)).
- **Troca de endereço (`ingress.hostname`, `ingress.tlsSecretName` ou `configs.externalProxy`):** o `SITEURL` e a configuração global e o filtro OAuth2 do GeoServer seguem o endereço novo no reinício. Mas o banco do GeoNode guarda o endereço antigo, que o boot só grava na primeira instalação: o domínio do Site, a URI de redirecionamento da aplicação OAuth2 `GeoServer` e as URLs absolutas de datasets, links, miniaturas e metadados. O login no GeoServer falha até corrigir. Depois do upgrade:

  ```sh
  kubectl exec deploy/<fullname>-django -- python manage.py migrate_baseurl -f \
    --source-address=http://endereco.antigo --target-address=https://endereco.novo
  # links de metadados (CSW) gravados nos layers do GeoServer
  kubectl exec deploy/<fullname>-django -- python manage.py sync_geonode_datasets --updatemetadata
  ```

  O `migrate_baseurl` troca o prefixo como texto: passe o esquema e o host exatos que estão no banco (por exemplo, o `SITEURL` antigo sem a barra final).

## Limitações conhecidas

- **Celery:** escalar exige `services.celery.splitRoles.enabled: true` e uma imagem cujo `celery-cmd` leia `CELERY__ROLE` (veja [Papéis do Celery](#papéis-do-celery)).
- **Migrations** rodam no boot do django, não num Job de hook.
- **Plugin backup-restore do GeoServer 2.27/2.28:** o chart contorna dois bugs (lock do GeoWebCache e restore com o carregador paralelo), corrigidos só no GeoServer 3.0.
