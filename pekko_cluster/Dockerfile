FROM eclipse-temurin:21-jdk

WORKDIR /app
COPY . .
RUN chmod +x ./gradlew && ./gradlew --no-daemon installDist

EXPOSE 50052 2551
CMD ["./build/install/pekko_cluster/bin/pekko_cluster"]
