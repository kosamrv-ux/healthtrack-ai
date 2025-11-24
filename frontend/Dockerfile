# =============================================================================
# HealthTrack AI — Frontend Dockerfile (React + Vite)
# =============================================================================

ARG NODE_VERSION=20

# ---------------------------------------------------------------------------
# Stage: development — hot-reload dev server
# ---------------------------------------------------------------------------
FROM node:${NODE_VERSION}-alpine AS development

WORKDIR /app

COPY package*.json ./
RUN npm ci

COPY . .

EXPOSE 5173

CMD ["npm", "run", "dev"]

# ---------------------------------------------------------------------------
# Stage: builder — compile production bundle
# ---------------------------------------------------------------------------
FROM node:${NODE_VERSION}-alpine AS builder

WORKDIR /app

COPY package*.json ./
RUN npm ci --omit=dev

COPY . .

ARG VITE_API_BASE_URL
ARG VITE_WS_URL
ARG VITE_APP_VERSION

ENV VITE_API_BASE_URL=${VITE_API_BASE_URL}
ENV VITE_WS_URL=${VITE_WS_URL}
ENV VITE_APP_VERSION=${VITE_APP_VERSION}

RUN npm run build

# ---------------------------------------------------------------------------
# Stage: production — serve via nginx
# ---------------------------------------------------------------------------
FROM nginx:1.25-alpine AS production

# Copy built assets
COPY --from=builder /app/dist /usr/share/nginx/html

# Nginx config: SPA routing (all paths → index.html)
COPY nginx.conf /etc/nginx/conf.d/default.conf

EXPOSE 80

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD wget -q -O /dev/null http://localhost/health || exit 1

CMD ["nginx", "-g", "daemon off;"]
