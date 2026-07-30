apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization

namespace: local-dev

resources:
  - ../../base

images:
  - name: k3d-local-registry:5000/__APP_NAME__
    newTag: dev
