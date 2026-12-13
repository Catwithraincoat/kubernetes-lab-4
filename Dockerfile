ARG SOURCE_DATE_EPOCH=1796083200

FROM maven:3.9.16-eclipse-temurin-21-alpine@sha256:308cba8b638ed7e4658cea3f8399066219466211c805f6d5728c3c9c7614661b AS builder
WORKDIR /build
COPY pom.xml .
COPY src/ src/
ARG SOURCE_DATE_EPOCH
RUN --mount=type=cache,target=/root/.m2/repository,sharing=locked \
    mvn -B -ntp -C -Dproject.build.outputTimestamp="${SOURCE_DATE_EPOCH}" verify \
    && touch -d "@${SOURCE_DATE_EPOCH}" target/app.jar

FROM eclipse-temurin:21.0.13.1_2-jre-alpine-3.24@sha256:5d7689f47d670aca766b9503a70bccc2d73b4eb9221ae8f714ae958313c4ce70 AS runtime
ENV SERVER_PORT=8080 \
    SPRING_APPLICATION_NAME=spring-health
COPY --from=builder --chmod=0444 /build/target/app.jar /app.jar
USER 10001:10001
EXPOSE 8080
HEALTHCHECK --interval=10s --timeout=3s --start-period=20s --retries=3 \
    CMD ["/bin/sh", "-ec", "exec wget -Y off -q -T 2 -O /dev/null \"http://127.0.0.1:${SERVER_PORT}/health\""]
ENTRYPOINT ["java", "-jar", "/app.jar"]
