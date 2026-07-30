apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: __APP_NAME__
spec:
  ingressClassName: nginx
  rules:
    - host: placeholder.local.cloud
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: __APP_NAME__
                port:
                  number: 80
