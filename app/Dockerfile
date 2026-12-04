FROM node:26-alpine3.24@sha256:6bd9ab43c0ec0190ca7b2d193906cb8b7edf6e7f4afa43ddeccd6452710bffb5 AS web
WORKDIR /web
COPY package*.json .
RUN npm ci
COPY . .
RUN npm run build

FROM node:26-alpine3.24@sha256:6bd9ab43c0ec0190ca7b2d193906cb8b7edf6e7f4afa43ddeccd6452710bffb5 AS api
WORKDIR /api
COPY package*.json .
RUN npm ci --omit=dev

FROM gcr.io/distroless/nodejs26-debian13:nonroot@sha256:077050cf9333a4f9e51239fa2d51edb4cb1d31047eb23bfc428a2b33218ddb98
WORKDIR /app
COPY --from=web /web/dist/ dist/
COPY --from=api /api/node_modules node_modules/
COPY server.js .
EXPOSE 3000
CMD [ "server.js" ]
