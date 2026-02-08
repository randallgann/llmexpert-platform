#!/bin/bash

# Update script for configuration files after migration
CLUSTER_DIR="/home/rgann/rag-widget-minikube-cluster"

echo "Updating configuration files..."

# Update docker-compose.yml
if [ -f "$CLUSTER_DIR/rag-widget/docker-compose.yml" ]; then
    sed -i "s|/home/rgann/test-landing-page|$CLUSTER_DIR/test-landing-page|g" "$CLUSTER_DIR/rag-widget/docker-compose.yml"
    sed -i "s|/home/rgann/chat-copilot|$CLUSTER_DIR/chat-copilot|g" "$CLUSTER_DIR/rag-widget/docker-compose.yml"
    echo "✓ Updated docker-compose.yml"
fi

# Update build-minikube-images.sh
if [ -f "$CLUSTER_DIR/rag-widget/scripts/build-minikube-images.sh" ]; then
    sed -i "s|/home/rgann/test-landing-page|$CLUSTER_DIR/test-landing-page|g" "$CLUSTER_DIR/rag-widget/scripts/build-minikube-images.sh"
    sed -i "s|/home/rgann/chat-copilot|$CLUSTER_DIR/chat-copilot|g" "$CLUSTER_DIR/rag-widget/scripts/build-minikube-images.sh"
    sed -i "s|/home/rgann/youtube-video-transcriptor|$CLUSTER_DIR/youtube-video-transcriptor|g" "$CLUSTER_DIR/rag-widget/scripts/build-minikube-images.sh"
    sed -i "s|/home/rgann/rag-widget|$CLUSTER_DIR/rag-widget|g" "$CLUSTER_DIR/rag-widget/scripts/build-minikube-images.sh"
    echo "✓ Updated build-minikube-images.sh"
fi

# Update any other shell scripts
for script in "$CLUSTER_DIR/rag-widget/scripts/"*.sh; do
    if [ -f "$script" ]; then
        sed -i "s|/home/rgann/rag-widget|$CLUSTER_DIR/rag-widget|g" "$script"
    fi
done

echo "Configuration updates complete!"
