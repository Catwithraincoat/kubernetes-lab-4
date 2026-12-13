# Лабораторная работа № 4. Оркестрация контейнеров

Сервис Spring Boot из [второй лабораторной](https://github.com/Catwithraincoat/docker-lab-2/pull/1) работает в локальном кластере Kubernetes. Один Deployment поддерживает две реплики приложения. Обе отвечают на `GET /health` через общий Service.

```text
С компьютера    127.0.0.1:8084 → NodePort 30080 ──┐
                                                  ├→ один из двух подов на порту 8080
Из кластера     spring-health:80 ─────────────────┘
```

## Подготовка

Понадобятся Git, работающий Docker с BuildKit, [kind](https://kind.sigs.k8s.io/docs/user/quick-start/), [kubectl](https://kubernetes.io/docs/tasks/tools/) и curl. Для первого запуска нужен доступ к Docker Hub и Maven Central. Java 21 и Maven устанавливать на компьютер не требуется. Порт `127.0.0.1:8084` должен быть свободен.

Проверено на macOS с Docker 29.4.3, kind 0.30.0, Kubernetes 1.34.0 и kubectl 1.34.1. Команды рассчитаны на Bash или Zsh.

```sh
git clone --branch lab-4 https://github.com/Catwithraincoat/kubernetes-lab-4.git
cd kubernetes-lab-4
export KUBECONFIG="$PWD/.kubeconfig"
```

Файл доступа к кластеру хранится в каталоге проекта и исключен из Git. В новом терминале повторите команду `export` из корня проекта.

## Запуск

Выберите один из двух способов. Оба создают кластер `lab-4` и разворачивают приложение в одноименном пространстве имен.

### Вручную

```sh
docker build --build-arg SOURCE_DATE_EPOCH=1796083200 -t spring-health:lab-4 .
kind create cluster --name lab-4 --config kind.yaml --wait 120s
kind load docker-image spring-health:lab-4 --name lab-4
kubectl apply -k k8s
kubectl -n lab-4 rollout status deployment/spring-health --timeout=150s
```

[Dockerfile](Dockerfile) собирает JAR из [исходников](src/main/java/example/health/HealthApplication.java) и копирует его в образ с JRE. У узла kind свое хранилище образов. Команда `kind load` переносит туда локальный образ, поэтому публиковать его в реестре не нужно. Если пропустить загрузку, поды с `imagePullPolicy: Never` получат статус `ErrImageNeverPull`.

### Через Ansible

Для этого способа дополнительно нужен Ansible. Если он не установлен, можно создать виртуальное окружение с Python 3.12.

```sh
python3.12 -m venv .venv
. .venv/bin/activate
python -m pip install ansible-core==2.19.11
```

Запустите [плейбук](deploy.yml) на локальной машине.

```sh
ansible-playbook -i localhost, deploy.yml
```

Плейбук выполняет те же шаги, дожидается готовности реплик и проверяет HTTP 200 и оба поля JSON. При повторном запуске он использует существующий кластер. Если исходники изменились и в kind загрузился новый образ с тем же тегом, плейбук перезапустит поды.

## Проверка

```sh
kubectl config current-context
kubectl get nodes
kubectl -n lab-4 get deploy,pod,svc
kubectl -n lab-4 get endpointslice
curl -i http://127.0.0.1:8084/health
```

Ожидаются контекст `kind-lab-4`, узел в состоянии `Ready`, две готовые реплики (`2/2`) и два адреса подов в EndpointSlice. Запрос с компьютера должен вернуть HTTP 200.

```json
{"status":"UP","application":"lab-4"}
```

Из пода можно обратиться к сервису по его DNS-имени. Следующая команда запускает `wget` внутри контейнера приложения. Ответ должен совпасть с результатом curl.

```sh
kubectl -n lab-4 exec deploy/spring-health -- wget -qO- http://spring-health/health
```

### Восстановление после удаления пода

Сравните имена подов до и после удаления одной реплики.

```sh
kubectl -n lab-4 get pods
pod=$(kubectl -n lab-4 get pods -l app=spring-health -o jsonpath='{.items[0].metadata.name}')
kubectl -n lab-4 delete pod "$pod"
kubectl -n lab-4 rollout status deployment/spring-health --timeout=150s
kubectl -n lab-4 get pods
curl -i http://127.0.0.1:8084/health
```

ReplicaSet создаст новый под взамен удаленного. У него будут другое имя и меньший возраст. Адрес сервиса останется прежним. Обе реплики размещены на одном узле, поэтому этот опыт показывает восстановление после потери пода, а отказ самого узла остановит стенд.

## Что изменилось по сравнению с Compose

| В проекте из лабы 2 | В Kubernetes |
| --- | --- |
| Сервис `app` | [Deployment](k8s/deployment.yaml) задает образ и число реплик. |
| Переменная `SPRING_APPLICATION_NAME` | [Kustomize](k8s/kustomization.yaml) создает ConfigMap со значением `lab-4`. При изменении значения меняется имя ConfigMap в шаблоне пода и начинается обновление реплик. |
| Проброс порта на компьютер | [kind.yaml](kind.yaml) связывает локальный порт 8084 с портом узла 30080. [Service](k8s/service.yaml) выбирает готовые поды по метке `app: spring-health`. |
| Docker HEALTHCHECK | Kubernetes проверяет `/health` тремя пробами. Startup дает приложению время на запуск, readiness управляет допуском к трафику, liveness позволяет перезапустить зависший контейнер. |
| `read_only`, `tmpfs`, `cap_drop` | Контейнер работает с UID/GID 10001, без дополнительных привилегий, с корневой файловой системой только для чтения. Для `/tmp` выделен том `emptyDir` в памяти размером до 32 МиБ. |

## Обновление и остановка

После изменения манифестов выполните `kubectl apply -k k8s`. Если изменился код приложения, повторите плейбук или обновите образ вручную. При прежнем теге образа Kubernetes сам не заменит уже работающие поды.

```sh
docker build --build-arg SOURCE_DATE_EPOCH=1796083200 -t spring-health:lab-4 .
kind load docker-image spring-health:lab-4 --name lab-4
kubectl -n lab-4 rollout restart deployment/spring-health
kubectl -n lab-4 rollout status deployment/spring-health --timeout=150s
```

Для диагностики используйте `kubectl -n lab-4 describe pods` и `kubectl -n lab-4 logs -l app=spring-health --tail=30 --prefix`.

Следующие команды удаляют учебный кластер вместе с приложением.

```sh
export KUBECONFIG="$PWD/.kubeconfig"
kind delete cluster --name lab-4
unset KUBECONFIG
```

## Скриншоты

**Узел kind, две готовые реплики и сервис NodePort**

![Состояние кластера и ресурсов в пространстве имен lab-4](screenshots/01-cluster.png)

**Запросы с компьютера и из пода**

![Адреса подов, HTTP 200 через curl и тот же JSON по имени сервиса внутри кластера](screenshots/02-health.png)

**Восстановление второй реплики**

![После удаления одного пода появился новый, обе реплики готовы и сервис отвечает](screenshots/03-recovery.png)
