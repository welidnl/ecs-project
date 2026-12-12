# Builder stage

FROM node:20-alpine AS builder
WORKDIR /app
COPY app/package.json ./
COPY app/ .
RUN rm -rf tests package.json README.md PRIVACY.md CNAME .gitignore

# Runtime stage

FROM nginxinc/nginx-unprivileged:1.27-alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=builder /app/ /usr/share/nginx/html/
EXPOSE 8080