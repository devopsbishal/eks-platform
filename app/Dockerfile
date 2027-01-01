FROM node:26.14.0-trixie@sha256:7cac8c49096be811e6fd4b965ace0998580f863837b09ad882cc236c461ac48a AS ui
WORKDIR /ui
COPY package*.json ./
RUN npm ci
COPY vite.config.js .
COPY web/ web/
RUN npm run build

FROM node:26.14.0-trixie@sha256:7cac8c49096be811e6fd4b965ace0998580f863837b09ad882cc236c461ac48a AS api
WORKDIR /api
COPY package*.json ./
RUN npm ci --omit=dev

FROM gcr.io/distroless/nodejs26-debian13:nonroot@sha256:1999add58ac3e8267655ac284abb7a518edd4bc39c2d41fa77beb50844421661
LABEL org.opencontainers.image.source=https://github.com/devopsbishal/eks-platform
WORKDIR /app
COPY --from=ui /ui/dist/ dist/
COPY --from=api /api/node_modules node_modules/
COPY server.js .
EXPOSE 3000
CMD [ "server.js" ]
