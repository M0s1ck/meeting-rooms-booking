# Helm-чарт бэкенда

В `values.yaml` заданы образ (`image`), число реплик (`replicaCount`), ресурсы
Deployment (`resources`), настройки ConfigMap (`config`) и имя общего Secret БД
(`database.existingSecret`). PostgreSQL может находиться в другом namespace;
Имя базы в `config.POSTGRES_DB` должно совпадать с конфигурацией PostgreSQL.

Имена ресурсов зависят от имени релиза. Селекторы Deployment
и Service включают `app.kubernetes.io/instance`, чтобы разделять Pod разных релизов.
Имя внешнего Secret БД по-прежнему задаётся через `database.existingSecret`.

Текущий HTTPRoute ссылается на `meeting-service`.

```sh
helm lint ./k8s/chart -f ./k8s/environments/dev.yaml
helm lint ./k8s/chart -f ./k8s/environments/prod.yaml
helm template meeting ./k8s/chart -n meeting-backend-dev -f ./k8s/environments/dev.yaml
```

Секрет постгреса надо копировать в каждый ns:

```sh
kubectl apply -n meeting-backend-prod -f ./k8s/infra/postgres/secret.yaml
kubectl apply -n meeting-backend-dev -f ./k8s/infra/postgres/secret.yaml
```

Деплой:

```sh
helm upgrade --install meeting-dev ./k8s/chart \
  -n meeting-backend-dev --create-namespace \
  -f ./k8s/environments/dev.yaml

helm upgrade --install meeting-prod ./k8s/chart \
  -n meeting-backend-prod --create-namespace \
  -f ./k8s/environments/prod.yaml
```
