FROM node:22-alpine
WORKDIR /app
COPY package.json ./
COPY dist ./dist
COPY dist-server ./dist-server
ENV HOST=0.0.0.0
USER node
CMD ["node", "dist-server/main.js"]
