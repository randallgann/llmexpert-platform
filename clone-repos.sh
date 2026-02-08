#!/bin/bash

# Clone all child repositories for the LLMExpert platform
# Run this script after cloning the parent llmexpert-platform repo

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "Cloning LLMExpert platform repositories..."
echo ""

# Define repositories
declare -A REPOS=(
    ["rag-widget"]="git@github.com:randallgann/rag-widget.git"
    ["chat-copilot"]="https://github.com/randallgann/rag-widget-chat-copilot.git"
    ["test-landing-page"]="git@github.com:randallgann/rag-widget-landing-page.git"
    ["youtube-video-transcriptor"]="git@github.com:randallgann/video-processing-service.git"
    ["electric-landing-page-template"]="git@github.com:randallgann/electric-landing-page-template.git"
)

# Clone each repo if it doesn't exist
for repo in "${!REPOS[@]}"; do
    if [ -d "$repo" ]; then
        echo "✓ $repo already exists, skipping..."
    else
        echo "→ Cloning $repo..."
        git clone "${REPOS[$repo]}" "$repo"
        echo "✓ $repo cloned successfully"
    fi
    echo ""
done

echo "All repositories cloned!"
echo ""
echo "Next steps:"
echo "  1. source setup-environment.sh"
echo "  2. cd rag-widget && npm install"
echo "  3. See README.md for more details"
