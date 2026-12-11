#!/bin/bash

# Clone all child repositories for the LLMExpert platform
# Run this script after cloning the parent llmexpert-platform repo

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "Cloning LLMExpert platform repositories..."
echo ""

# Define repositories (name:url pairs)
REPOS="
rag-widget|git@github.com:randallgann/rag-widget.git
chat-copilot|git@github.com:randallgann/rag-widget-chat-copilot.git
youtube-video-transcriptor|git@github.com:randallgann/video-processing-service.git
electric-landing-page-template|git@github.com:randallgann/llmexpert-landing-page.git
"

# Clone each repo if it doesn't exist
echo "$REPOS" | while IFS='|' read -r repo url; do
    [ -z "$repo" ] && continue
    if [ -d "$repo" ]; then
        echo "✓ $repo already exists, skipping..."
    else
        echo "→ Cloning $repo..."
        if git clone "$url" "$repo"; then
            echo "✓ $repo cloned successfully"
        else
            echo "✗ $repo not cloned (chat-copilot is private; the rest are public)"
        fi
    fi
    echo ""
done

echo "All repositories cloned!"
echo ""
echo "Next steps:"
echo "  1. source setup-environment.sh"
echo "  2. cd rag-widget && npm install"
echo "  3. See README.md for more details"
