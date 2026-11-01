FROM node:20-alpine
ENV NODE_ENV=production
WORKDIR /chaincode
COPY package.json ./
RUN npm install --omit=dev && npm cache clean --force
COPY . .
USER node
CMD ["sh", "-c", "exec npm start -- --peer.address \"$CORE_PEER_ADDRESS\" --chaincode-id-name \"$CORE_CHAINCODE_ID_NAME\""]
