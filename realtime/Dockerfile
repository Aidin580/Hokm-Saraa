# Hokm Saraa realtime server. Build context = repository root:
#   docker build -f realtime/Dockerfile -t hokm-realtime .
FROM node:22-alpine
WORKDIR /app

COPY realtime/package.json ./
RUN npm install --omit=dev && npm cache clean --force

# tsconfig paths (@/* -> src/*) are resolved by tsx at runtime.
COPY tsconfig.json ./tsconfig.json
COPY src ./src
COPY realtime ./realtime

ENV NODE_ENV=production
EXPOSE 8080
CMD ["./node_modules/.bin/tsx", "realtime/server.ts"]
