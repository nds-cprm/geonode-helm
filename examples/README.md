# Exemplos de instalação do chart geonode

Arquivos de values para subir o GeoNode num cluster de laboratório, sem nenhuma senha versionada. Uma instalação combina três arquivos:

1. **Modo**, que define as imagens e o tipo de projeto:
   - [`values-geonode.yaml`](values-geonode.yaml): GeoNode oficial, com as imagens `docker.io/geonode/*`;
   - [`values-opengeosgb.yaml`](values-opengeosgb.yaml): opengeosgb, um projeto derivado do geonode-project, com imagens sem root.
2. **Plataforma**, em [`platforms/`](platforms/), que define ingress, DNS do nginx, volumes e heap do GeoServer:
   - `minikube.yaml`;
   - `openshift-local.yaml`;
   - `rancher-desktop.yaml`.
3. **Senhas**, num arquivo gerado na sua máquina por [`gerar-segredos.sh`](gerar-segredos.sh) e nunca versionado.

O Redis, o memcached e o PostgreSQL com PostGIS vêm embutidos no chart (subcharts), o que serve para laboratório. Em produção, use um PostgreSQL externo (`postgresql.enabled: false` e `configs.postgres.host`) e os `existingSecret`, que estão descritos no `values.yaml`.

Para homologação e produção há ainda [`resources.yaml`](resources.yaml), com `requests` e `limits` sugeridos para cada componente e o heap do GeoServer proporcional ao limite do container. Veja [Recursos](#recursos).

O [README do chart](../helm/geonode/README.md) explica os modos, as chaves principais, a segurança, o backup e as limitações conhecidas.

Os comandos abaixo rodam na raiz do repositório.

## 1. Gerar as senhas

```sh
sh examples/gerar-segredos.sh            # cria values.segredos.yaml (permissão 600)
```

- **O que o script faz:** grava senhas aleatórias em hexadecimal para todos os campos obrigatórios do chart. O nome `values.segredos.yaml` está no `.gitignore` (padrão `values.*.yaml`).
- **O arquivo nunca é sobrescrito.** As senhas de admin do GeoNode e do GeoServer só valem na primeira instalação, então guarde esse arquivo enquanto a instalação existir.
- **Para reinstalar do zero:** apague o release, os PVCs e o arquivo, e gere outro.

## 2. Escolher a plataforma

| | minikube | OpenShift Local (CRC) | Rancher Desktop (k3s) |
|---|---|---|---|
| Ingress | addon `ingress` (ingress-nginx), `className: nginx` | Route criada a partir do Ingress | Traefik, `className: traefik` |
| Endereço | `<nome>.<minikube ip>.nip.io` | `<release>.<namespace>.apps-crc.testing` | `<nome>.localhost` |
| DNS do nginx (`resolver`) | `kube-dns`, 10.96.0.10 | `dns-default` (openshift-dns), 10.217.4.10 | `kube-dns`, 10.43.0.10 |
| Volumes | `standard` (hostPath), ReadWriteMany aceito | `crc-csi-hostpath-provisioner`, ReadWriteMany aceito | `local-path`, só ReadWriteOnce |
| Modo GeoNode oficial (root) | roda | precisa da SCC `anyuid` | roda |
| Modo opengeosgb (sem root) | roda | roda na `restricted-v2` | roda |
| Memória mínima sugerida para a VM | 12 GB | 20 GB (o próprio OpenShift usa uns 10 GB) | 12 GB |

O IP do DNS de cada plataforma é o padrão dela. Se o `resolver` estiver errado, o nginx não sobe; confira com o comando que está no arquivo da plataforma.

### minikube

```sh
minikube start --memory 12g --cpus 6 --disk-size 40g
minikube addons enable ingress
kubectl create namespace geonode

helm install geonode ./helm/geonode -n geonode \
  -f examples/values-opengeosgb.yaml \
  -f examples/platforms/minikube.yaml \
  -f values.segredos.yaml \
  --set ingress.hostname=geonode.$(minikube ip).nip.io
```

- **Endereço:** o site abre em `http://geonode.<minikube ip>.nip.io`. O nip.io resolve esse nome para o IP do minikube; se não houver acesso a ele, ponha o nome no `/etc/hosts`.
- **Uploads:** o ingress-nginx limita o corpo da requisição a 1 MB e a espera pela resposta a 60 s. O `minikube.yaml` tira esses limites por anotação, porque sem isso os uploads de dados falham com 413.

### OpenShift Local (CRC)

```sh
crc config set memory 20480
crc config set cpus 8
crc config set disk-size 80
crc start
eval $(crc oc-env)
oc login -u kubeadmin https://api.crc.testing:6443    # a senha aparece no fim do "crc start"
oc new-project geonode

# Só no modo GeoNode oficial: as imagens rodam como root. Com release "geonode", a ServiceAccount é "geonode".
oc adm policy add-scc-to-user anyuid -z geonode -n geonode

helm install geonode ./helm/geonode -n geonode \
  -f examples/values-geonode.yaml \
  -f examples/platforms/openshift-local.yaml \
  -f values.segredos.yaml
```

- **Endereço:** o site abre em `http://geonode.geonode.apps-crc.testing`. O CRC já resolve `*.apps-crc.testing` na máquina.
- **Timeout:** o roteador do OpenShift corta respostas em 30 s por padrão. A anotação `haproxy.router.openshift.io/timeout` vai do Ingress para a Route e aumenta esse prazo.
- **Subcharts:** Redis, memcached e PostgreSQL recebem o UID da SCC (`global.compatibility.openshift.adaptSecurityContext: auto`).
- **Formulário web:** o console do OpenShift mostra o formulário do `values.schema.json` para charts que vêm de um repositório Helm cadastrado (`HelmChartRepository` ou `ProjectHelmChartRepository`).

### Rancher Desktop (k3s)

Nas preferências do Rancher Desktop: Kubernetes habilitado, Traefik habilitado (é o padrão) e pelo menos 12 GB de memória para a VM.

```sh
kubectl create namespace geonode

helm install geonode ./helm/geonode -n geonode \
  -f examples/values-opengeosgb.yaml \
  -f examples/platforms/rancher-desktop.yaml \
  -f values.segredos.yaml \
  --set ingress.hostname=geonode.localhost
```

- **Endereço:** o Traefik escuta nas portas 80 e 443 da máquina, e os navegadores resolvem `*.localhost` para 127.0.0.1, então o site abre em `http://geonode.localhost`.
- **Volumes:** o `local-path` só aceita ReadWriteOnce, e por isso o `rancher-desktop.yaml` troca o modo de acesso dos volumes. Num nó só, os pods que dividem um volume rodam juntos sem problema.
- **Uploads demorados:** se forem cortados, ajuste os timeouts do entrypoint `web` do Traefik por um `HelmChartConfig` do k3s.

### Cluster RKE2 gerenciado pelo Rancher

Parta do `minikube.yaml`, não do `rancher-desktop.yaml`, e ajuste:

- **ingress:** o RKE2 vem com ingress-nginx. Use `className: nginx` e as mesmas anotações de tamanho e timeout do `minikube.yaml`.
- **`resolver`:** o IP do Service do CoreDNS, que costuma ser 10.43.0.10 (`kubectl get svc -n kube-system rke2-coredns-rke2-coredns -o jsonpath='{.spec.clusterIP}'`).
- **volumes:** com mais de um nó, os volumes ReadWriteMany pedem uma StorageClass que os suporte, como Longhorn com RWX ou NFS. O `local-path` (ReadWriteOnce) só funciona se todos os pods ficarem no mesmo nó.
- **Pod Security:** com o perfil CIS, o RKE2 aplica o PSA `restricted` aos namespaces. As imagens do modo oficial rodam como root e são barradas; use o modo opengeosgb ou isente o namespace.
- **Apps do Rancher:** o catálogo (Apps) instala o chart a partir de um repositório Helm. O formulário de lá vem de um `questions.yaml`, que o chart ainda não tem; sem ele, a instalação é pela edição do YAML.

## 3. Acompanhar a instalação

```sh
kubectl get pods -n geonode -w
```

Na primeira subida, o django migra o banco e o GeoServer prepara o data dir. Leva de 3 a 10 minutos, dependendo do download das imagens. O usuário e a senha de admin estão em `configs.admin` no `values.segredos.yaml`.

Para remover tudo:

```sh
helm uninstall geonode -n geonode
kubectl delete namespace geonode      # remove também os PVCs e os dados
```

## Recursos

O chart deixa `resources: {}` no django, no celery, no GeoServer e no nginx: os pods ficam BestEffort, o que basta no laboratório. Com o padrão, só recebem `resources` os init containers e os pods do `helm test` (`utilityImage.resources`) e o Redis, o memcached e o PostgreSQL embutidos.

Em homologação e produção, comece pelo [`resources.yaml`](resources.yaml) e ajuste com medições (`kubectl top pods`), em uso normal e durante uploads grandes:

| Componente | requests | limits |
|---|---|---|
| nginx | 100m / 128Mi | 512Mi |
| django (com `configs.uwsgi.config`: 12 workers, `reload-on-rss: 512`) | 1 CPU / 3Gi | 6Gi |
| celery | 500m / 2Gi | 6Gi |
| GeoServer | 1 CPU / 5Gi | 6Gi |
| backup (`configs.backupRestore.resources`) | 250m / 1Gi | 4Gi |

- **Sem limite de CPU** no django, no celery e no GeoServer: causa throttling na JVM e no uWSGI sem proteger nada.
- **Workers do django:** a memória acompanha o número de workers ocupados. Medido no minikube, nos dois modos: 0,7 GiB parado e ~0,16 GiB por worker ocupado (~3 GiB com 16). Para o limite, conte 0,7 GiB + `processes` × (`reload-on-rss` − 100 MiB). A CPU satura antes da memória: ~0,3 core por worker ocupado. Sugestões: homologação com 8 workers, 500m / 2Gi e limite de 5Gi; produção com 16 workers (`cheaper: 4`), 2 CPUs / 4Gi e limite de 8Gi.
- **HPA:** o render falha quando `autoscaling.enabled` está ligado e falta `requests` (ou `limits`) do recurso usado como meta, porque o HPA não calcula o uso sem eles.
- **`ResourceQuota`:** num namespace com cota de CPU ou memória, todo container precisa de `resources`, inclusive o backup.

### Heap do GeoServer proporcional ao pod

O default do chart fixa o heap em `-Xms4G -Xmx4G`. Com limite de memória de 4Gi, o container é morto (OOMKill) quando o heap enche, porque a JVM usa memória além do heap (metaspace, threads, buffers nativos). Em vez de manter o `-Xmx` e o limite em sincronia, o `resources.yaml` faz o heap acompanhar o limite:

```yaml
services:
  geoserver:
    resources:
      requests: {cpu: "1", memory: 5Gi}
      limits: {memory: 6Gi}
configs:
  geoserver:
    javaOpts: >-
      -Djava.awt.headless=true
      -XX:InitialRAMPercentage=70
      -XX:MaxRAMPercentage=70
      ...demais opções do default do chart, sem -Xms e -Xmx...
```

Medido com a imagem `opengeosgb-geoserver:2.28.6` (JDK 17):

| Limite de memória do container | Heap |
|---|---|
| 6Gi | 4,2 GiB |
| 8Gi | 5,6 GiB |
| sem limite, nó de 32 GiB | 21 GiB |

- **Tire o `-Xms` e o `-Xmx`.** Se ficarem, eles valem e o percentual é ignorado (com `-Xmx2G` e limite de 6Gi, o heap ficou em 2 GiB).
- **Sempre com limite de memória.** Sem ele, a JVM calcula o heap sobre a memória do nó.
- **A lista inteira:** o `GEOSERVER_JAVA_OPTS` substitui todo o `JAVA_OPTS` da imagem, por isso o exemplo repete as outras opções do default do chart.

## Testes

- **minikube:** testado em 2026-12-12 (Kubernetes 1.32, addon ingress), com os arquivos deste diretório sem mudanças e Redis, memcached e PostgreSQL embutidos.
  - **Resultado:** os dois modos subiram em menos de 4 minutos. Pelo Ingress (nip.io), a home e o catálogo responderam, um upload de GeoJSON de 9 MB terminou pelo Celery e o WMS GetMap devolveu a imagem.
  - **Anotação de tamanho:** sem a anotação `proxy-body-size`, o mesmo upload recebe 413 do ingress-nginx.
- **OpenShift Local:** os arquivos de exemplo não foram testados no CRC. Values de laboratório equivalentes já rodaram nele: o modo oficial com a SCC `anyuid` e o modo opengeosgb na `restricted-v2`, ambos com os subcharts embutidos.
- **Imagens oficiais sem root:** testado em 2026-12-12 no minikube, emulando a SCC `restricted-v2` (UID aleatório, GID 0, sem capabilities). É o que acontece no OpenShift sem a `anyuid`. A instalação falha, e por isso o modo oficial continua rootful:
  - **django:** sem entrada no `/etc/passwd`, `HOME` vira `/`, e o entrypoint para ao gravar `/.override_env` (`Permission denied`). Além disso, `/usr/src/geonode` e `/var/log` não são graváveis por esse UID;
  - **GeoServer:** o entrypoint faz `source /root/.bashrc` na linha 4 e sai com erro (`/root` não é legível). O init `copy-geoserver-data-if-necessary` funciona;
  - **nginx:** o entrypoint para ao criar `/geonode-certificates`. Depois disso esbarraria em `/etc/nginx`, `/var/cache/nginx` e `/var/run`, que não são graváveis, e nas portas 80 e 443, que exigem root;
  - **celery:** fica no init esperando o django;
  - **Redis, memcached e PostgreSQL (Bitnami):** sobem normalmente.
- **Rancher Desktop e RKE2:** não testados. As configurações seguem os padrões dessas distribuições: Traefik, `local-path`, DNS em 10.43.0.10 e PSA do perfil CIS.
