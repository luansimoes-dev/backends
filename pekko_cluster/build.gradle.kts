plugins {
    java
    application
    id("com.google.protobuf") version "0.9.5"
}

repositories {
    mavenCentral()
}

val pekkoVersion = "1.1.5"
val scalaVersion = "2.13"

dependencies {
    implementation("org.apache.pekko:pekko-actor-typed_${scalaVersion}:${pekkoVersion}")
    implementation("org.apache.pekko:pekko-cluster-typed_${scalaVersion}:${pekkoVersion}")
    implementation("org.apache.pekko:pekko-cluster-sharding-typed_${scalaVersion}:${pekkoVersion}")
    implementation("org.apache.pekko:pekko-serialization-jackson_${scalaVersion}:${pekkoVersion}")
    implementation("org.apache.pekko:pekko-persistence-typed_${scalaVersion}:${pekkoVersion}")
    implementation("org.apache.pekko:pekko-persistence-jdbc_${scalaVersion}:1.1.1")
    implementation("org.apache.pekko:pekko-discovery_${scalaVersion}:${pekkoVersion}")

    implementation("org.postgresql:postgresql:42.7.8")
    implementation("com.zaxxer:HikariCP:6.3.3")
    implementation("com.fasterxml.jackson.core:jackson-databind:2.18.3")
    implementation("com.typesafe:config:1.4.3")
    implementation("ch.qos.logback:logback-classic:1.5.18")
    implementation("org.slf4j:slf4j-api:2.0.17")

    implementation("io.grpc:grpc-netty-shaded:1.77.0")
    implementation("io.grpc:grpc-protobuf:1.77.0")
    implementation("io.grpc:grpc-stub:1.77.0")
    implementation("com.google.protobuf:protobuf-java:4.31.1")
    compileOnly("javax.annotation:javax.annotation-api:1.3.2")

    testImplementation("org.junit.jupiter:junit-jupiter:5.12.2")
    testImplementation("org.junit.platform:junit-platform-launcher:1.12.2")
    testImplementation("org.apache.pekko:pekko-actor-testkit-typed_${scalaVersion}:${pekkoVersion}")
}

protobuf {
    protoc {
        artifact = "com.google.protobuf:protoc:4.31.1"
    }
    plugins {
        create("grpc") {
            artifact = "io.grpc:protoc-gen-grpc-java:1.77.0"
        }
    }
    generateProtoTasks {
        all().configureEach {
            plugins {
                create("grpc")
            }
        }
    }
}

java {
    toolchain {
        languageVersion.set(JavaLanguageVersion.of(21))
    }
}

application {
    mainClass.set("com.shogi.pekko.Main")
}

tasks.test {
    useJUnitPlatform()
}
