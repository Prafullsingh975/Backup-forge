FROM mongo:7.0.12

RUN apt-get update && apt-get install -y awscli gzip

WORKDIR /backup

COPY backup.sh /backup.sh
RUN chmod +x /backup.sh

CMD ["/backup.sh"]