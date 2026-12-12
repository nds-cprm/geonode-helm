#!/bin/sh
# Gera um arquivo de values com senhas aleatórias para os exemplos.
# Uso: sh examples/gerar-segredos.sh [arquivo]   (padrão: values.segredos.yaml, ignorado pelo git)
# Não sobrescreve um arquivo existente: as senhas de admin só valem na primeira instalação,
# e trocar as do banco ou do Redis exige trocar também no serviço.
set -eu

out="${1:-values.segredos.yaml}"
if [ -e "$out" ]; then
    echo "gerar-segredos: $out já existe; não foi alterado" >&2
    exit 1
fi

# Hexadecimal: atende às regras de caracteres do chart (shell, URL do banco e do broker)
rnd() { openssl rand -hex "$1"; }

umask 077
cat > "$out" <<EOF
# Gerado por examples/gerar-segredos.sh em $(date -u +%Y-%m-%dT%H:%M:%SZ). Não versione.
configs:
  django:
    secretKey: "$(rnd 32)"
  admin:
    password: "$(rnd 12)"
  geoserver:
    admin:
      password: "$(rnd 12)"
  oAuth2:
    apiKey: "$(rnd 16)"
    clientId: "$(rnd 20)"
    secret: "$(rnd 32)"
  postgres:
    db:
      password: "$(rnd 16)"
    geoDb:
      password: "$(rnd 16)"
redis:
  auth:
    password: "$(rnd 16)"
postgresql:
  auth:
    postgresPassword: "$(rnd 16)"
EOF
echo "gerar-segredos: senhas gravadas em $out (permissão 600)" >&2
