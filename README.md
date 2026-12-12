# geonode-helm

Chart Helm para instalar o [GeoNode](https://geonode.org/) 5.x no Kubernetes ou no OpenShift, tanto o GeoNode oficial quanto projetos derivados do geonode-project, como o opengeosgb.

- **[helm/geonode/](helm/geonode/README.md):** o chart. O README dele explica os modos, os valores obrigatórios, as chaves principais, a segurança, o backup e as limitações conhecidas.
- **[CHANGELOG](helm/geonode/CHANGELOG.md):** mudanças de cada versão do chart.
- **[examples/](examples/README.md):** values de laboratório para minikube, OpenShift Local e Rancher Desktop, com um script que gera as senhas, e recursos sugeridos para homologação e produção.

Instalação de laboratório, a partir da raiz do repositório:

```sh
sh examples/gerar-segredos.sh
helm install geonode ./helm/geonode -n geonode \
  -f examples/values-opengeosgb.yaml \
  -f examples/platforms/minikube.yaml \
  -f values.segredos.yaml \
  --set ingress.hostname=geonode.$(minikube ip).nip.io
```

Licença: GPL-3.0 ([LICENSE](LICENSE)).
