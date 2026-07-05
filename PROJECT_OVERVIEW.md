# LLMExpert.io - YouTube RAG Widget Platform

## Executive Summary

LLMExpert.io is a sophisticated SaaS platform that enables YouTube content creators to add AI-powered Q&A widgets to their websites. The platform processes YouTube videos through transcription, creates searchable vector embeddings, and provides an embeddable chat interface that allows website visitors to ask questions about the creator's video content.

## 🚀 Key Features

### For Content Creators
- **One-Click YouTube Channel Integration**: Connect your YouTube channel and automatically process all videos
- **Customizable Chat Widget**: Embed an AI-powered chat interface on any website
- **Real-time Processing Status**: Monitor video transcription and processing in real-time
- **Usage Analytics**: Track queries, token usage, and engagement metrics
- **Multi-Model Support**: Choose between different AI models (GPT-4, GPT-3.5) for responses

### For End Users
- **Intelligent Q&A**: Ask questions about any video content from the creator
- **Context-Aware Responses**: Get accurate answers based on actual video transcripts
- **Persistent Chat Sessions**: Continue conversations across multiple visits
- **Fast Response Times**: Optimized vector search for instant context retrieval

## 🏗️ Architecture Overview

### Microservices Architecture

The platform consists of 6 main microservices orchestrated in Kubernetes:

1. **Landing Page Service** (Port 3003)
   - Public-facing marketing website
   - Built with React, TypeScript, and Tailwind CSS
   - Handles initial user onboarding

2. **API Service** (Port 3001)
   - Main backend API and dashboard UI
   - Node.js/Express with TypeScript
   - Handles authentication, user management, and orchestration
   - Serves the admin dashboard for authenticated users

3. **PostgreSQL Database** (Port 5432)
   - Stores user data, channel information, and session metadata
   - Maintains relationships between users, channels, and videos

4. **Qdrant Vector Database** (Port 6333)
   - Stores video transcript embeddings
   - Enables semantic search across video content
   - Provides sub-second query response times

5. **Chat Copilot WebAPI** (Port 3080)
   - Microsoft Semantic Kernel implementation
   - Handles AI model interactions
   - Manages conversation context and memory

6. **YouTube Video Transcriptor Service**
   - Processes YouTube videos asynchronously
   - Uses Replicate's Whisper API for transcription
   - Manages GCP storage and Pub/Sub messaging

## 🔐 Security Architecture

### Authentication & Authorization

#### Auth0 Integration with PKCE
The platform implements OAuth 2.0 Authorization Code Flow with PKCE (Proof Key for Code Exchange) for enhanced security:

- **No Client Secrets in Frontend**: PKCE eliminates the need for client secrets in browser code
- **Code Challenge/Verifier**: Cryptographically secure token exchange
- **Refresh Token Rotation**: Automatic token rotation for enhanced security
- **HttpOnly Cookies**: Refresh tokens stored in secure, HttpOnly cookies

#### Authenticated Fetch Pattern
A sophisticated `authenticatedFetch` mechanism ensures secure API communication:

```javascript
// Client-side implementation
const authenticatedFetch = async (url, options) => {
  // Automatically includes auth token
  // Handles token refresh transparently
  // Maintains security across all API calls
}
```

**Key Security Features:**
- Automatic token refresh before expiration
- State token mechanism prevents token exposure in URLs
- CSRF protection through state parameter validation
- Fallback mechanisms for strict browser privacy settings

### API Security Layers

1. **JWT Token Validation**: All API endpoints validate Auth0-issued JWTs
2. **Rate Limiting**: Prevents abuse with configurable limits per endpoint
3. **CORS Configuration**: Strict origin validation
4. **Security Headers**: Comprehensive security headers (CSP, HSTS, X-Frame-Options)
5. **Input Validation**: Strict validation on all user inputs

## 🔧 Technical Implementation Details

### Video Processing Pipeline

1. **Video Discovery**
   - YouTube API integration fetches channel metadata
   - Automatic detection of new videos

2. **Asynchronous Processing**
   ```
   User Request → API Service → Pub/Sub Topic → Transcriptor Service
                      ↑                              ↓
                 WebSocket ← Status Updates ← Progress Topic
   ```

3. **Transcription Process**
   - Downloads video using yt-dlp
   - Extracts audio and splits into 5-minute chunks
   - Uploads to Google Cloud Storage
   - Processes through Whisper API (OpenAI or Fast variant)
   - Combines results into structured JSON

4. **Vector Embedding**
   - Chunks transcripts into semantic units
   - Generates embeddings using OpenAI's embedding model
   - Stores in Qdrant with metadata (video ID, timestamps, title)

### Real-time Updates via WebSocket

The platform uses SignalR for real-time communication:
- Video processing status updates
- Live chat responses
- System notifications

### Kubernetes Deployment

#### Development Environment (Minikube)
```yaml
Services:
- api-service: Main API and dashboard
- frontend: Landing page
- postgres: Database
- qdrant: Vector database
- chat-copilot-webapi: AI service
- youtube-video-transcriptor: Processing service
```

#### Production Environment
- **Hosting**: Google Kubernetes Engine (GKE)
- **SSL/TLS**: Let's Encrypt with cert-manager
- **Ingress**: NGINX Ingress Controller
- **Domains**: 
  - Production: https://llmexpert.io
  - Development: https://rag-widget.local

## 📊 Technology Stack

### Frontend
- **Framework**: React 18 with TypeScript
- **Styling**: Tailwind CSS
- **State Management**: React Context API
- **Real-time**: SignalR client
- **Build**: Webpack 5

### Backend
- **Runtime**: Node.js 18+ with TypeScript
- **Framework**: Express.js
- **Database ORM**: TypeORM
- **Authentication**: Auth0 with PKCE
- **Message Queue**: Google Cloud Pub/Sub
- **Storage**: Google Cloud Storage

### AI/ML
- **Transcription**: Replicate Whisper API
- **Embeddings**: OpenAI Embeddings API
- **LLM**: OpenAI GPT-4/GPT-3.5
- **Orchestration**: Microsoft Semantic Kernel

### Infrastructure
- **Container**: Docker
- **Orchestration**: Kubernetes
- **CI/CD**: GitHub Actions (planned)
- **Monitoring**: Kubernetes native monitoring
- **Secrets**: Kubernetes Secrets with GCP Secret Manager

## 🎯 Use Cases

### Content Creators
1. **Educational YouTubers**: Enable students to ask questions about lecture content
2. **Tutorial Creators**: Provide instant help for coding/DIY tutorials
3. **Podcast Hosts**: Make long-form content searchable and queryable
4. **Product Reviewers**: Allow viewers to ask specific product questions

### Business Applications
1. **Customer Support**: Transform video documentation into interactive help
2. **Training Materials**: Make corporate training videos interactive
3. **Marketing Content**: Enhance engagement with video marketing materials

## 📈 Performance Metrics

- **Transcription Speed**: ~10x real-time with Fast Whisper
- **Query Response Time**: <2 seconds average
- **Vector Search**: Sub-100ms for most queries
- **Concurrent Users**: Supports 100+ concurrent chat sessions
- **Uptime**: 99.9% availability target

## 🚦 Current Status

### Completed Features ✅
- Full authentication system with Auth0 PKCE
- YouTube channel integration
- Video transcription pipeline
- Vector database integration
- Chat interface with persistent sessions
- Real-time status updates
- Dashboard UI
- Kubernetes deployment scripts
- Programmatic `/v1` REST API — API-key auth, channel-scoped authz, query, read + write, cost governance (M1–M4)
- Self-hosted APISIX + etcd gateway with edge enforcement (forward-auth, rate-limit, spend pre-gate)
- MCP server — thin stateless shim exposing `/v1` as tools to AI agents (`/mcp`)

### In Progress 🔨
- Payment processing integration
- Usage analytics dashboard
- Widget customization UI
- Multi-language support

### Planned Features 📋
- Custom AI model fine-tuning
- Video timestamp linking in responses
- Export conversation history
- Team collaboration features
- Official API SDKs / CLI + developer portal (the `/v1` API + MCP server are already live)
- Auth0 M2M for partner API access; `document` / `website` source ingestion

## 🤝 Open Source Commitment

While the platform is currently in active development, we are committed to sharing our learnings with the community:

### What We're Sharing
1. **Architecture Patterns**: Microservices design for AI applications
2. **Security Best Practices**: PKCE implementation guides
3. **Integration Guides**: YouTube API, Whisper, Vector databases
4. **Deployment Scripts**: Kubernetes configurations

### Future Open Source Plans
- Extract and open-source the widget SDK
- Publish authentication middleware as npm package
- Share vector search optimization techniques
- Create public API client libraries

## 📚 Technical Documentation

Comprehensive documentation is available for:
- [API Reference](./docs/API.md)
- [Authentication Flow](./docs/Authentication.md)
- [Deployment Guide](./docs/KubernetesDeployment.md)
- [Security Practices](./docs/SecurityBestPractices.md)
- [Architecture Details](./docs/Architecture.md)

## 🛠️ Getting Started for Developers

### Prerequisites
- Node.js 18+
- Docker and Docker Compose
- Kubernetes (Minikube for local development)
- Google Cloud Project (for transcription service)
- Auth0 Account

### Quick Start
```bash
# Clone repositories
git clone [repo-url]

# Install dependencies
npm install

# Set up environment variables
cp .env.example .env
# Edit .env with your credentials

# Start local development
npm run dev

# Or use Docker Compose
docker-compose up -d
```

## 📬 Contact & Support

- **Website**: https://llmexpert.io
- **GitHub**: [Coming Soon]
- **Email**: [Contact Email]
- **Blog**: [Blog URL]

## 📄 License

Copyright © 2024 - All Rights Reserved

*Note: While the platform is proprietary, we are actively working on extracting and open-sourcing non-core components that can benefit the developer community.*

---

**Built with ❤️ by a solo developer over 6-7 months of dedicated work**