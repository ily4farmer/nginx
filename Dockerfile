FROM nginx:stable-alpine

RUN apk add --no-cache curl ca-certificates

ENV NGINX_ENVSUBST_OUTPUT_DIR=/etc/nginx
ENV NGINX_ENVSUBST_FILTER=^TLS_

COPY ./conf/nginx.conf.template /etc/nginx/templates/nginx.conf.template

EXPOSE 80 443