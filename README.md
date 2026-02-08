# LLMExpert Platform

Platform repository for [llmexpert.io](https://llmexpert.io) - containing all microservice repositories for the RAG Widget Kubernetes cluster.

## Quick Start (New Machine)

```bash
# 1. Clone the platform repo
git clone git@github.com:randallgann/llmexpert-platform.git
cd llmexpert-platform

# 2. Clone all child repositories
chmod +x clone-repos.sh
./clone-repos.sh

# 3. Set up environment
source setup-environment.sh
```

## Directory Structure

```
llmexpert-platform/
├── rag-widget/                      # Main API service and dashboard
├── chat-copilot/                    # Semantic kernel chat service
├── test-landing-page/               # Marketing landing page (frontend)
├── youtube-video-transcriptor/      # Video transcription service
├── electric-landing-page-template/  # Landing page template
├── clone-repos.sh                   # Script to clone all child repos
├── setup-environment.sh             # Environment setup script
├── update-configs.sh                # Configuration update script
├── ARCHITECTURE_DIAGRAMS.md         # System architecture documentation
├── PROJECT_OVERVIEW.md              # Project overview
└── SHARING_STRATEGY.md              # Knowledge sharing documentation
```

## Child Repositories

| Service | Repository | Description |
|---------|------------|-------------|
| API Service | [rag-widget](https://github.com/randallgann/rag-widget) | Main API, dashboard UI, and embeddable widget |
| Chat Service | [rag-widget-chat-copilot](https://github.com/randallgann/rag-widget-chat-copilot) | Semantic Kernel chat backend |
| Landing Page | [rag-widget-landing-page](https://github.com/randallgann/rag-widget-landing-page) | Marketing landing page |
| Transcriptor | [video-processing-service](https://github.com/randallgann/video-processing-service) | YouTube video transcription |
| Landing Template | [electric-landing-page-template](https://github.com/randallgann/electric-landing-page-template) | Landing page template |

## Development

Each repository maintains its own git history and can be developed independently.

### Working with individual services:

```bash
# API Service (Node.js)
cd rag-widget && npm install && npm run dev

# Chat Copilot (.NET)
cd chat-copilot/webapi && dotnet run

# Landing Page (React)
cd test-landing-page && npm install && npm start

# Transcriptor (Python)
cd youtube-video-transcriptor && python cloud-vm-processor.py
```

## Deployment

### SIT Environment (GKE)

```bash
# Ensure correct context
kubectl config use-context gke_rag-widget_us-central1-a_rag-widget-sit

# Build and deploy a service
cd rag-widget
docker build -t us-central1-docker.pkg.dev/rag-widget/sit-images/api-service:latest .
docker push us-central1-docker.pkg.dev/rag-widget/sit-images/api-service:latest
kubectl rollout restart deployment/api-service -n rag-widget-sit
```

### Local Development (Minikube)

```bash
cd rag-widget
./scripts/build-minikube-images.sh
./scripts/deploy-minikube.sh
```

## Documentation

- [ARCHITECTURE_DIAGRAMS.md](./ARCHITECTURE_DIAGRAMS.md) - System architecture and diagrams
- [PROJECT_OVERVIEW.md](./PROJECT_OVERVIEW.md) - Detailed project overview
- [SHARING_STRATEGY.md](./SHARING_STRATEGY.md) - Knowledge sharing strategy
- [rag-widget/CLAUDE.md](./rag-widget/CLAUDE.md) - Development guide (after cloning)
