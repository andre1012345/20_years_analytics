# Mahout 0.9 on a REAL distributed Hadoop 1.2.1 cluster (1 master + N workers).
# Base: eclipse-temurin 8 (Ubuntu, still maintained). The old openjdk:8-jdk
# images are Debian stretch/buster whose apt repos are dead -> apt-get fails.
# Every container is built from THIS one image; role is chosen at runtime.
FROM eclipse-temurin:8-jdk

ENV HADOOP_VERSION=1.2.1 \
    MAHOUT_VERSION=0.9 \
    HADOOP_HOME=/opt/hadoop \
    MAHOUT_HOME=/opt/mahout \
    HADOOP_HOME_WARN_SUPPRESS=true \
    DEBIAN_FRONTEND=noninteractive

ENV HADOOP_CONF_DIR=${HADOOP_HOME}/conf \
    PATH=${HADOOP_HOME}/bin:${MAHOUT_HOME}/bin:${PATH}

# --- OS deps: ssh is REQUIRED (master ssh's into workers to launch daemons) ---
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      openssh-server openssh-client rsync wget ca-certificates procps netcat-openbsd python3 \
 && rm -rf /var/lib/apt/lists/*

# --- One SSH keypair, baked into the image. Because every container shares this
#     image, they share this key -> the master can ssh into any worker with no
#     password. This is the trick that makes start-dfs.sh work across containers. ---
RUN mkdir -p /run/sshd \
 && ssh-keygen -t rsa -N "" -f /root/.ssh/id_rsa \
 && cat /root/.ssh/id_rsa.pub >> /root/.ssh/authorized_keys \
 && chmod 600 /root/.ssh/authorized_keys \
 && printf "Host *\n  StrictHostKeyChecking no\n  UserKnownHostsFile /dev/null\n  LogLevel QUIET\n" > /root/.ssh/config \
 && sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config

# --- Hadoop 1.2.1 ---
RUN wget -q https://archive.apache.org/dist/hadoop/common/hadoop-${HADOOP_VERSION}/hadoop-${HADOOP_VERSION}.tar.gz \
 && tar -xzf hadoop-${HADOOP_VERSION}.tar.gz -C /opt \
 && mv /opt/hadoop-${HADOOP_VERSION} ${HADOOP_HOME} \
 && rm hadoop-${HADOOP_VERSION}.tar.gz

# --- Mahout 0.9 (old naming: mahout-distribution-0.9, no "apache-" prefix) ---
RUN wget -q https://archive.apache.org/dist/mahout/${MAHOUT_VERSION}/mahout-distribution-${MAHOUT_VERSION}.tar.gz \
 && tar -xzf mahout-distribution-${MAHOUT_VERSION}.tar.gz -C /opt \
 && mv /opt/mahout-distribution-${MAHOUT_VERSION} ${MAHOUT_HOME} \
 && rm mahout-distribution-${MAHOUT_VERSION}.tar.gz

# --- Cluster config (Hadoop 1.x: conf/, fs.default.name, JobTracker; NOT YARN) ---
# Every daemon on every node points at the "master" hostname (resolved by
# Compose DNS). slaves lists the workers the master will ssh into.
RUN set -eu; \
    echo "export JAVA_HOME=${JAVA_HOME}" >> ${HADOOP_CONF_DIR}/hadoop-env.sh; \
    printf '%s\n' \
      '<?xml version="1.0"?>' '<configuration>' \
      '  <property><name>fs.default.name</name><value>hdfs://master:9000</value></property>' \
      '  <property><name>hadoop.tmp.dir</name><value>/opt/hadoop-data/tmp</value></property>' \
      '</configuration>' > ${HADOOP_CONF_DIR}/core-site.xml; \
    printf '%s\n' \
      '<?xml version="1.0"?>' '<configuration>' \
      '  <property><name>dfs.replication</name><value>2</value></property>' \
      '  <property><name>dfs.permissions</name><value>false</value></property>' \
      '</configuration>' > ${HADOOP_CONF_DIR}/hdfs-site.xml; \
    printf '%s\n' \
      '<?xml version="1.0"?>' '<configuration>' \
      '  <property><name>mapred.job.tracker</name><value>master:9001</value></property>' \
      '</configuration>' > ${HADOOP_CONF_DIR}/mapred-site.xml; \
    printf '%s\n' 'master' > ${HADOOP_CONF_DIR}/masters; \
    printf '%s\n' 'worker1' 'worker2' 'worker3' > ${HADOOP_CONF_DIR}/slaves; \
    mkdir -p /opt/hadoop-data/tmp

COPY entrypoint.sh /entrypoint.sh
# Windows editors/git may save this with CRLF -> strip \r or bash fails with
# "/bin/bash^M: bad interpreter". This makes the build Windows-proof.
RUN sed -i 's/\r$//' /entrypoint.sh && chmod +x /entrypoint.sh

EXPOSE 9000 9001 50030 50070
ENTRYPOINT ["/entrypoint.sh"]
