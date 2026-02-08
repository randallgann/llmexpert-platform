# Architecture Diagrams - LLMExpert.io

## System Architecture Overview

```mermaid
graph TB
    subgraph "Client Layer"
        Browser[Web Browser]
        Widget[Embedded Widget]
    end
    
    subgraph "Ingress Layer"
        Ingress[NGINX Ingress<br/>SSL/TLS Termination]
    end
    
    subgraph "Application Layer"
        Landing[Landing Page<br/>:3003]
        API[API Service<br/>+ Dashboard UI<br/>:3001]
        ChatAPI[Chat Copilot<br/>WebAPI<br/>:3080]
    end
    
    subgraph "Processing Layer"
        Transcriptor[YouTube Video<br/>Transcriptor]
        PubSub[Google Cloud<br/>Pub/Sub]
        GCS[Google Cloud<br/>Storage]
    end
    
    subgraph "Data Layer"
        Postgres[(PostgreSQL<br/>:5432)]
        Qdrant[(Qdrant Vector DB<br/>:6333)]
    end
    
    subgraph "External Services"
        Auth0[Auth0<br/>Authentication]
        YouTube[YouTube API]
        Replicate[Replicate<br/>Whisper API]
        OpenAI[OpenAI API]
    end
    
    Browser --> Ingress
    Widget --> Ingress
    Ingress --> Landing
    Ingress --> API
    Ingress --> ChatAPI
    
    API --> Auth0
    API --> Postgres
    API --> Qdrant
    API --> PubSub
    API --> YouTube
    
    ChatAPI --> OpenAI
    ChatAPI --> Qdrant
    
    Transcriptor --> PubSub
    Transcriptor --> GCS
    Transcriptor --> Replicate
    Transcriptor --> Qdrant
    
    PubSub --> API
```

## Authentication Flow (PKCE)

```mermaid
sequenceDiagram
    participant User
    participant Browser
    participant API
    participant Auth0
    
    User->>Browser: Click Login
    Browser->>Browser: Generate code_verifier
    Browser->>Browser: Generate code_challenge
    Browser->>Auth0: Redirect to /authorize<br/>with code_challenge
    Auth0->>User: Show login form
    User->>Auth0: Enter credentials
    Auth0->>Browser: Redirect with auth code
    Browser->>API: POST /api/auth/callback<br/>with code & code_verifier
    API->>Auth0: Exchange code for tokens<br/>with code_verifier
    Auth0->>API: Return tokens
    API->>API: Store refresh token<br/>in HttpOnly cookie
    API->>Browser: Return access token<br/>via state token
    Browser->>Browser: Store access token<br/>in memory
    
    Note over Browser,API: Subsequent API Calls
    Browser->>API: API request with<br/>Bearer token
    API->>API: Validate JWT
    API->>Browser: Return data
    
    Note over Browser,API: Token Refresh
    Browser->>API: POST /api/auth/refresh
    API->>Auth0: Refresh token
    Auth0->>API: New tokens<br/>(with rotation)
    API->>Browser: New access token
```

## Video Processing Pipeline

```mermaid
graph LR
    subgraph "Initiation"
        User[User] --> Dashboard[Dashboard UI]
        Dashboard --> API[API Service]
    end
    
    subgraph "Message Queue"
        API --> Publish[Publish to<br/>Pub/Sub Topic]
        Publish --> Queue[video-processing-requests]
    end
    
    subgraph "Processing"
        Queue --> Transcriptor[Transcriptor Service]
        Transcriptor --> Download[Download Video]
        Download --> Extract[Extract Audio]
        Extract --> Split[Split into<br/>5-min chunks]
        Split --> Upload[Upload to GCS]
        Upload --> Whisper[Send to<br/>Whisper API]
        Whisper --> Combine[Combine Results]
    end
    
    subgraph "Storage"
        Combine --> JSON[Save Transcript<br/>to GCS]
        Combine --> Embed[Generate<br/>Embeddings]
        Embed --> Vector[Store in<br/>Qdrant]
    end
    
    subgraph "Status Updates"
        Transcriptor --> Progress[Publish Progress]
        Progress --> StatusTopic[video-processing-progress]
        StatusTopic --> StatusSub[API subscribes]
        StatusSub --> WebSocket[WebSocket to UI]
    end
```

## Chat Query Flow

```mermaid
sequenceDiagram
    participant User
    participant Widget
    participant API
    participant ChatCopilot
    participant Qdrant
    participant OpenAI
    
    User->>Widget: Enter question
    Widget->>API: POST /api/query
    API->>API: Validate auth token
    API->>ChatCopilot: Forward query
    ChatCopilot->>Qdrant: Search vectors
    Qdrant->>ChatCopilot: Return relevant chunks
    ChatCopilot->>ChatCopilot: Build context
    ChatCopilot->>OpenAI: Send prompt<br/>with context
    OpenAI->>ChatCopilot: Generate response
    ChatCopilot->>API: Return response
    API->>API: Track usage
    API->>Widget: Send response
    Widget->>User: Display answer
```

## Kubernetes Deployment Architecture

```mermaid
graph TB
    subgraph "Kubernetes Cluster"
        subgraph "Ingress"
            Ingress[NGINX Ingress Controller]
        end
        
        subgraph "Deployments"
            Landing[Landing Page<br/>Replicas: 1]
            API[API Service<br/>Replicas: 1-3<br/>HPA enabled]
            Chat[Chat Copilot<br/>Replicas: 1-2]
            Trans[Transcriptor<br/>Replicas: 1-10<br/>HPA enabled]
        end
        
        subgraph "StatefulSets"
            Postgres[PostgreSQL<br/>Replicas: 1<br/>PVC: 10Gi]
            Qdrant[Qdrant<br/>Replicas: 1<br/>PVC: 20Gi]
        end
        
        subgraph "Services"
            LandingSvc[landing-svc<br/>:3003]
            APISvc[api-service<br/>:3001]
            ChatSvc[chat-copilot-svc<br/>:3080]
            PostgresSvc[postgres-svc<br/>:5432]
            QdrantSvc[qdrant-svc<br/>:6333]
        end
        
        subgraph "ConfigMaps & Secrets"
            Config[ConfigMaps<br/>- gcp-config<br/>- app-config]
            Secrets[Secrets<br/>- auth0-secret<br/>- postgres-secret<br/>- api-keys]
        end
    end
    
    Ingress --> LandingSvc --> Landing
    Ingress --> APISvc --> API
    Ingress --> ChatSvc --> Chat
    
    API --> PostgresSvc --> Postgres
    API --> QdrantSvc --> Qdrant
    Chat --> QdrantSvc
    
    Trans --> Config
    Trans --> Secrets
    API --> Config
    API --> Secrets
```

## Data Model Overview

```mermaid
erDiagram
    User ||--o{ Channel : owns
    User ||--o{ Widget : creates
    User ||--o{ ChatSession : has
    User ||--o{ TokenTransaction : tracks
    
    Channel ||--o{ Video : contains
    Channel ||--o{ Widget : has
    Channel ||--o{ ChatSession : hosts
    
    Video ||--o{ Transcript : has
    Video ||--o{ VectorEmbedding : generates
    
    ChatSession ||--o{ ChatMessage : contains
    ChatSession }o--|| Channel : belongs_to
    ChatSession }o--|| User : belongs_to
    
    Widget }o--|| Channel : displays
    Widget ||--o{ WidgetConfig : has
    
    User {
        string id PK
        string email
        string auth0_id
        datetime created_at
        json metadata
    }
    
    Channel {
        string id PK
        string user_id FK
        string youtube_channel_id
        string title
        json metadata
        datetime last_sync
    }
    
    Video {
        string id PK
        string channel_id FK
        string youtube_video_id
        string title
        string status
        datetime processed_at
    }
    
    ChatSession {
        string id PK
        string user_id FK
        string channel_id FK
        string external_session_id
        datetime created_at
        boolean is_active
    }
```

## Security Architecture

```mermaid
graph TB
    subgraph "External Access"
        Internet[Internet Traffic]
    end
    
    subgraph "Edge Security"
        CDN[CDN/DDoS Protection]
        WAF[Web Application Firewall]
        SSL[SSL/TLS Termination]
    end
    
    subgraph "Authentication Layer"
        Auth0[Auth0 PKCE Flow]
        JWT[JWT Validation]
        RBAC[Role-Based Access]
    end
    
    subgraph "API Security"
        RateLimit[Rate Limiting]
        Validation[Input Validation]
        CORS[CORS Policy]
        CSP[Content Security Policy]
    end
    
    subgraph "Data Security"
        Encryption[Encryption at Rest]
        Transit[Encryption in Transit]
        Secrets[K8s Secrets Management]
    end
    
    Internet --> CDN
    CDN --> WAF
    WAF --> SSL
    SSL --> Auth0
    Auth0 --> JWT
    JWT --> RBAC
    RBAC --> RateLimit
    RateLimit --> Validation
    Validation --> CORS
    CORS --> CSP
    CSP --> Encryption
    Encryption --> Transit
    Transit --> Secrets
```

## Component Communication Matrix

```mermaid
graph LR
    subgraph "Service Communication"
        API[API Service]
        Chat[Chat Copilot]
        Trans[Transcriptor]
        Landing[Landing Page]
        
        API -->|REST| Chat
        API -->|PubSub| Trans
        Trans -->|PubSub| API
        Landing -->|REST| API
        API -->|WebSocket| Landing
    end
    
    subgraph "Data Access"
        API2[API Service]
        Chat2[Chat Copilot]
        Trans2[Transcriptor]
        
        Postgres[(PostgreSQL)]
        Qdrant[(Qdrant)]
        GCS[(GCS)]
        
        API2 --> Postgres
        API2 --> Qdrant
        Chat2 --> Qdrant
        Trans2 --> GCS
        Trans2 --> Qdrant
    end
```

## Scaling Strategy

```mermaid
graph TB
    subgraph "Horizontal Scaling"
        API[API Service<br/>Min: 1, Max: 3<br/>CPU Target: 70%]
        Trans[Transcriptor<br/>Min: 1, Max: 10<br/>CPU Target: 60%]
        Chat[Chat Copilot<br/>Min: 1, Max: 2<br/>Memory Target: 80%]
    end
    
    subgraph "Vertical Scaling"
        Postgres[PostgreSQL<br/>Start: 2GB RAM<br/>Max: 8GB RAM]
        Qdrant[Qdrant<br/>Start: 4GB RAM<br/>Max: 16GB RAM]
    end
    
    subgraph "Queue Scaling"
        PubSub[Pub/Sub<br/>Auto-scales based<br/>on message volume]
    end
    
    Load[Load Balancer] --> API
    Load --> Trans
    Load --> Chat
```

---

These diagrams can be rendered in any Markdown viewer that supports Mermaid (GitHub, GitLab, many documentation tools). They provide a comprehensive visual understanding of the LLMExpert.io architecture.