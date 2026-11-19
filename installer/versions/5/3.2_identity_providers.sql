CREATE TABLE IF NOT EXISTS `identity_providers` (
    `id` int(11) NOT NULL AUTO_INCREMENT,
    `instance` varchar(32) NULL DEFAULT NULL COMMENT 'NULL makes the provider available on every instance',
    `code` varchar(32) NOT NULL COMMENT 'used in the login and redirect URLs',
    `description` varchar(191) NOT NULL COMMENT 'shown on the log in button',
    `issuer` varchar(191) NOT NULL COMMENT 'OpenID Connect issuer, discovery is read from issuer/.well-known/openid-configuration',
    `client_id` varchar(191) NOT NULL,
    `client_secret` text NOT NULL,
    `scope` varchar(191) NOT NULL DEFAULT 'openid email profile',
    `enabled` tinyint(1) NOT NULL DEFAULT 1,
    `require_verified_email` tinyint(1) NOT NULL DEFAULT 1 COMMENT 'refuse ID tokens without email_verified, turn off for providers that never send it',
    PRIMARY KEY (`id`),
    UNIQUE KEY `instance_code` (`instance`, `code`)
);

CREATE TABLE IF NOT EXISTS `identity_provider_domains` (
    `id` int(11) NOT NULL AUTO_INCREMENT,
    `identity_provider_id` int(11) NOT NULL,
    `domain` varchar(191) NOT NULL COMMENT 'email domain allowed to log in, or * for any domain',
    `role` enum('admin','superadmin') NOT NULL DEFAULT 'admin' COMMENT 'role given to users created by this rule',
    `auto_register` tinyint(1) NOT NULL DEFAULT 0 COMMENT 'create a Libki user on first log in if none exists',
    PRIMARY KEY (`id`),
    UNIQUE KEY `identity_provider_domain` (`identity_provider_id`, `domain`),
    CONSTRAINT `fk_identity_provider_domains_provider`
        FOREIGN KEY (`identity_provider_id`)
        REFERENCES `identity_providers` (`id`)
        ON DELETE CASCADE
        ON UPDATE CASCADE
);

CREATE TABLE IF NOT EXISTS `identity_provider_users` (
    `id` int(11) NOT NULL AUTO_INCREMENT,
    `identity_provider_id` int(11) NOT NULL,
    `user_id` int(11) NOT NULL,
    `subject` varchar(255) NOT NULL COMMENT 'the sub claim the provider sends for this user',
    PRIMARY KEY (`id`),
    UNIQUE KEY `identity_provider_user` (`identity_provider_id`, `user_id`),
    KEY `identity_provider_subject` (`identity_provider_id`, `subject`),
    CONSTRAINT `fk_identity_provider_users_provider`
        FOREIGN KEY (`identity_provider_id`)
        REFERENCES `identity_providers` (`id`)
        ON DELETE CASCADE
        ON UPDATE CASCADE,
    CONSTRAINT `fk_identity_provider_users_user`
        FOREIGN KEY (`user_id`)
        REFERENCES `users` (`id`)
        ON DELETE CASCADE
        ON UPDATE CASCADE
);
