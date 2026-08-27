# Container with AWS CLI v2 + PowerShell 7 (and bash) to run the deploy/validate/teardown scripts
# without requiring any local install of the AWS CLI or PowerShell.
FROM mcr.microsoft.com/powershell:7.4-ubuntu-22.04

RUN apt-get update \
    && apt-get install -y --no-install-recommends curl unzip zip jq ca-certificates less groff \
    && curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscliv2.zip \
    && unzip -q /tmp/awscliv2.zip -d /tmp \
    && /tmp/aws/install \
    && rm -rf /tmp/awscliv2.zip /tmp/aws \
    && apt-get purge -y --auto-remove unzip \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /workspace
COPY . .

ENTRYPOINT ["pwsh"]
CMD ["-NoLogo"]
