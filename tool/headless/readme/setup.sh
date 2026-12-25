# Sourced by start.sh in a run with --sample: the clouds of the README pictures.
# Two are real and answer from inside the container: "Home server" (SFTP) and
# "Photo archive" (S3). The others are there to be seen in the list, and have
# made-up sign-ins that work nowhere.
cp -a /sample/home/. "$HOME/"
cp -a /sample/server /sample/archive /tmp/

secret="$("$rclone" obscure sample)"
token='{"access_token":"sample","token_type":"Bearer","refresh_token":"sample","expiry":"2040-01-01T00:00:00Z"}'
cat >"$XDG_CONFIG_HOME/rclone/rclone.conf" <<CONF
[Google Drive]
type = drive
scope = drive
token = $token

[Family OneDrive]
type = onedrive
drive_id = sample
drive_type = personal
token = $token

[Dropbox]
type = dropbox
token = $token

[Home server]
type = sftp
host = 127.0.0.1
port = 8022
user = sample
pass = $secret
shell_type = none

[Photo archive]
type = s3
provider = Rclone
endpoint = http://127.0.0.1:8023
access_key_id = sample
secret_access_key = sample-secret
force_path_style = true

[Choir recordings]
type = pcloud
token = $token
airclone_folder = Clubs

[Garden club newsletters and minutes since 2012]
type = b2
account = sample
key = sample
airclone_folder = Clubs
CONF

# As fast as a good home connection, so a copy is still running in its picture.
serve sftp /tmp/server --addr 127.0.0.1:8022 --user sample --pass sample --bwlimit 7M
serve s3 /tmp/archive --addr 127.0.0.1:8023 --auth-key sample,sample-secret
