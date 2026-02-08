#!/bin/bash

# Environment setup script for the LLMExpert platform
# Source this file: source setup-environment.sh

# Automatically detect the cluster directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export CLUSTER_DIR="$SCRIPT_DIR"

export RAG_WIDGET_DIR="$CLUSTER_DIR/rag-widget"
export TRANSCRIPTOR_DIR="$CLUSTER_DIR/youtube-video-transcriptor"
export LANDING_PAGE_DIR="$CLUSTER_DIR/test-landing-page"
export CHAT_COPILOT_DIR="$CLUSTER_DIR/chat-copilot"
export LANDING_TEMPLATE_DIR="$CLUSTER_DIR/electric-landing-page-template"

echo "LLMExpert Platform environment configured:"
echo ""
echo "  CLUSTER_DIR=$CLUSTER_DIR"
echo "  RAG_WIDGET_DIR=$RAG_WIDGET_DIR"
echo "  CHAT_COPILOT_DIR=$CHAT_COPILOT_DIR"
echo "  TRANSCRIPTOR_DIR=$TRANSCRIPTOR_DIR"
echo "  LANDING_PAGE_DIR=$LANDING_PAGE_DIR"
echo "  LANDING_TEMPLATE_DIR=$LANDING_TEMPLATE_DIR"
echo ""

# Add rag-widget scripts to PATH for easy access
if [ -d "$RAG_WIDGET_DIR/scripts" ]; then
    export PATH="$RAG_WIDGET_DIR/scripts:$PATH"
    echo "Added $RAG_WIDGET_DIR/scripts to PATH"
fi
