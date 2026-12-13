-- Schema used for the dummy-data test: a simplified xtrachain app model.
-- Percona Server for MySQL 8.4, database "xtra".
DROP TABLE IF EXISTS job_events, backup_jobs, backups, chains, hosts, app_users;

CREATE TABLE app_users (
    id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    email       VARCHAR(255) NOT NULL UNIQUE,
    role        ENUM('admin','operator','viewer') NOT NULL DEFAULT 'viewer',
    created_at  TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE hosts (
    id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    name        VARCHAR(64) NOT NULL UNIQUE,
    address     VARCHAR(45) NOT NULL,
    engine      ENUM('mysql','postgres') NOT NULL,
    version     VARCHAR(32) NOT NULL,
    created_at  TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE chains (
    id           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    host_id      BIGINT UNSIGNED NOT NULL,
    kind         ENUM('full','incremental') NOT NULL,
    base_lsn     BIGINT NOT NULL,
    started_at   DATETIME NOT NULL,
    finished_at  DATETIME NULL,
    size_bytes   BIGINT NOT NULL,
    status       ENUM('ok','failed','running') NOT NULL,
    KEY chains_host_started (host_id, started_at DESC),
    KEY chains_status_started (status, started_at DESC),
    CONSTRAINT fk_chains_host FOREIGN KEY (host_id) REFERENCES hosts(id)
) ENGINE=InnoDB;

CREATE TABLE backups (
    id           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    chain_id     BIGINT UNSIGNED NOT NULL,
    lsn          BIGINT NOT NULL,
    taken_at     DATETIME NOT NULL,
    duration_ms  INT NOT NULL,
    size_bytes   BIGINT NOT NULL,
    compressed   ENUM('none','zstd','lz4') NOT NULL,
    status       ENUM('ok','failed') NOT NULL,
    KEY backups_chain_taken (chain_id, taken_at DESC),
    KEY backups_status (status),
    CONSTRAINT fk_backups_chain FOREIGN KEY (chain_id) REFERENCES chains(id)
) ENGINE=InnoDB;

CREATE TABLE backup_jobs (
    id           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    backup_id    BIGINT UNSIGNED NOT NULL,
    step         ENUM('stream','prepare','verify','ship') NOT NULL,
    started_at   DATETIME NOT NULL,
    duration_ms  INT NOT NULL,
    exit_code    SMALLINT NOT NULL,
    KEY jobs_backup (backup_id),
    CONSTRAINT fk_jobs_backup FOREIGN KEY (backup_id) REFERENCES backups(id)
) ENGINE=InnoDB;

CREATE TABLE job_events (
    id           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    job_id       BIGINT UNSIGNED NOT NULL,
    at           DATETIME NOT NULL,
    level        ENUM('info','warn','error') NOT NULL,
    message      VARCHAR(255) NOT NULL,
    KEY events_job_at (job_id, at),
    KEY events_level (level),
    CONSTRAINT fk_events_job FOREIGN KEY (job_id) REFERENCES backup_jobs(id)
) ENGINE=InnoDB;
