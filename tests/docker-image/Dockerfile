# docker-image-test.yml が docker-image.yml の自己テストに使う最小のイメージ。
#
# パッチ版とダイジェストを固定しない。Renovate の config:recommended は tests/ 配下を
# 更新しないため、固定すると古いまま残る。
FROM alpine:3.25

# ベースイメージに残る脆弱性が trivy image の指摘にならないよう、修正版へ上げる。
RUN apk upgrade --no-cache

USER 65534:65534

CMD ["sh", "-c", "echo \"docker-image-test uid=$(id -u)\""]
