# backup-s3

Prosty, szyfrowany backup katalogów na S3-compatible storage (MinIO, AWS S3, Cloudflare R2, Backblaze B2, Wasabi).

- **`rclone`** zamiast `aws` CLI — w apt na każdym Debianie/Ubuntu, S3-compat od pierwszego dnia, retry/multipart out-of-the-box.
- **`age`** do szyfrowania — recipientci są **public keys** (w tym `age-plugin-yubikey`), prywatne nigdy nie dotykają hosta z backupami.
- **systemd timer** zamiast cron — randomizacja, persistent, łatwiejszy debug przez `journalctl`.
- Jeden plik konfiguracyjny, jeden plik rclone-remote.

## Instalacja

Wymagane: Debian 12+, Ubuntu 22.04+ (lub cokolwiek z `rclone` i `age` w apt).

```bash
git clone https://github.com/filip-zienowicz/backup-s3.git
cd backup-s3
sudo ./install.sh
```

Instalator:
1. `apt install rclone age`
2. kopiuje `backup-s3.sh` → `/usr/local/bin/backup-s3`
3. zakłada `/etc/backup-s3.conf` i `/etc/backup-s3/rclone.conf` z przykładami (jeśli jeszcze nie ma)
4. tworzy `backup-s3.service` + `backup-s3.timer` (codziennie 03:30 ±15 min)

## Konfiguracja

### `/etc/backup-s3.conf`
```bash
RCLONE_REMOTE="s3-backup"
BUCKET_NAME="my-backup-bucket"
BACKUP_DIRS="/root /home /usr/local/bin /etc /opt"

ENCRYPT_ENABLED=true
RECIPIENTS=(
    "age1example0replaceme..."
    "age1yubikey1example..."
)
```

### `/etc/backup-s3/rclone.conf`
```ini
[s3-backup]
type = s3
provider = Minio
access_key_id = TWOJ_KLUCZ
secret_access_key = TWOJ_SEKRET
endpoint = https://s3.example.com
region = us-east-1
```

Plik `rclone.conf.example` ma gotowe szablony dla AWS, R2, B2.

## Użycie

Ręcznie:
```bash
sudo backup-s3
```

Włącz harmonogram:
```bash
sudo systemctl enable --now backup-s3.timer
systemctl list-timers backup-s3.timer
journalctl -u backup-s3 -n 50
```

## Co dokładnie się dzieje

1. `tar -czf` katalogów z `BACKUP_DIRS` → `${TEMP_DIR}/backup-${hostname}-${timestamp}.tar.gz`
2. (opcjonalnie) `age -r ... -o file.age file` — recipientci z `RECIPIENTS`. Plaintext archive jest natychmiast usuwany.
3. `rclone copyto` → `s3://${BUCKET_NAME}/${SERVER_NAME}/backup-...-.tar.gz.age`
4. Cleanup `TEMP_DIR` (przez `trap EXIT`, działa też przy crashu)

## Odszyfrowanie

Na hoście z prywatnym kluczem age:
```bash
rclone copy s3-backup:my-backup-bucket/myhost/backup-myhost-2026-01-15_03-30.tar.gz.age .
age -d -i ~/.age/id.txt -o backup.tar.gz backup-myhost-2026-01-15_03-30.tar.gz.age
tar -xzf backup.tar.gz
```

Z Yubikey:
```bash
age -d -i <(age-plugin-yubikey --identity) -o backup.tar.gz backup-...age
```

## Storage class

`STORAGE_CLASS` w configu:
- **MinIO** — ignoruje wszystko poza `STANDARD` i `REDUCED_REDUNDANCY`. Zostaw `STANDARD`.
- **AWS S3** — `STANDARD_IA` (taniej >30 dni), `GLACIER`, `DEEP_ARCHIVE`.
- **R2** — jedna klasa, ignoruje pole.

## Bezpieczeństwo

- `RECIPIENTS` to **public keys** — bezpiecznie commitować do publicznego repo.
- `rclone.conf` ma `access_key_id` + `secret_access_key` — **nigdy nie commituj**, `chmod 600`.
- Klucz prywatny age zostaje **wyłącznie** na hoście odzyskiwania, nigdy na hostach z backupami.

## Licencja

MIT
