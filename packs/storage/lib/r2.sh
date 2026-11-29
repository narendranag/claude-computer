# shellcheck shell=bash
# The storage pack's rclone remotes, sourced by its tools after lib/common.sh (cc_need, cc_secret).
# ---- rclone remotes from the secrets store -------------------------------
# No rclone.conf with keys on disk: remotes are defined through environment variables
# for the lifetime of one script.
#   r2:       Cloudflare R2. r2.access_key_id, r2.secret_access_key, r2.endpoint, r2.bucket.
#   rescrypt: rclone crypt over r2:<bucket>/resources. r2-crypt.password, r2-crypt.salt
#             (the second password).
# After cc_r2_env, "$CC_R2_BUCKET" holds the bucket name.
cc_r2_env() {
  cc_need rclone
  export RCLONE_CONFIG_R2_TYPE=s3
  export RCLONE_CONFIG_R2_PROVIDER=Cloudflare
  export RCLONE_CONFIG_R2_ACL=private
  export RCLONE_CONFIG_R2_NO_CHECK_BUCKET=true
  RCLONE_CONFIG_R2_ACCESS_KEY_ID="$(cc_secret r2 access_key_id)"; export RCLONE_CONFIG_R2_ACCESS_KEY_ID
  RCLONE_CONFIG_R2_SECRET_ACCESS_KEY="$(cc_secret r2 secret_access_key)"; export RCLONE_CONFIG_R2_SECRET_ACCESS_KEY
  RCLONE_CONFIG_R2_ENDPOINT="$(cc_secret r2 endpoint)"; export RCLONE_CONFIG_R2_ENDPOINT
  CC_R2_BUCKET="$(cc_secret r2 bucket)"; export CC_R2_BUCKET
}

cc_crypt_env() {
  cc_r2_env
  export RCLONE_CONFIG_RESCRYPT_TYPE=crypt
  export RCLONE_CONFIG_RESCRYPT_REMOTE="r2:$CC_R2_BUCKET/resources"
  export RCLONE_CONFIG_RESCRYPT_FILENAME_ENCRYPTION=standard
  export RCLONE_CONFIG_RESCRYPT_DIRECTORY_NAME_ENCRYPTION=true
  RCLONE_CONFIG_RESCRYPT_PASSWORD="$(cc_secret r2-crypt password | rclone obscure -)"; export RCLONE_CONFIG_RESCRYPT_PASSWORD
  RCLONE_CONFIG_RESCRYPT_PASSWORD2="$(cc_secret r2-crypt salt | rclone obscure -)"; export RCLONE_CONFIG_RESCRYPT_PASSWORD2
}
