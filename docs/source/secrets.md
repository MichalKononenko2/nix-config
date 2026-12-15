# Encrypting secrets with agenix

This repository stores secrets as age ciphertext under `secrets/`. The ciphertext
is committed; the plaintext never is. This page walks through the whole loop,
including what to do when a friend or another machine needs access.

The most common failure is not cryptographic. agenix needs its rules file, and
the secret names in that file are resolved relative to the rules file's
directory. See {ref}`secrets-troubleshooting` if a command is not finding the
right file.

## Recipients and identities

There are two halves of every key pair, and they do different jobs:

- A **recipient** is a public key. It goes in `secrets/agenix-rules.nix` and is
  safe to commit, post in chat, or share with a friend. It is only used when
  encrypting.
- An **identity** is the matching private key. It stays on the machine that
  needs to decrypt, or in an offline backup. It is never committed.

Encryption needs only the recipients. Decryption needs an identity that matches
one of them. That is why you can encrypt a secret for `tianma2` from `artax`,
even though `artax` cannot decrypt it.

## Enter the development shell

The dev shell provides the `agenix` CLI and exports `AGENIX_RULES` with an
absolute path to `secrets/agenix-rules.nix`:

```sh
direnv allow
agenix --version
echo "$AGENIX_RULES"
```

If you are not using direnv, `nix develop` runs the same shell hook. If
`AGENIX_RULES` is empty, you can set it yourself from the repository root:

```sh
export AGENIX_RULES="$PWD/secrets/agenix-rules.nix"
```

The absolute path is deliberate. agenix resolves both the rules file and the
secret names against the rules file's directory, so `agenix -e agent.age` works
from anywhere in the repository.

## The rules file

`secrets/agenix-rules.nix` maps each ciphertext file to the public keys that may
decrypt it. Only public keys belong here:

```nix
let
  tianma2 = "ssh-ed25519 AAAAC3Nza...";
in
{
  "agent.age".publicKeys = [ tianma2 ];
}
```

The name on the left is relative to `secrets/`. To get a host's public key,
read it on that host:

```sh
cat /etc/ssh/ssh_host_ed25519_key.pub
```

That public key can be copied anywhere. The private key at
`/etc/ssh/ssh_host_ed25519_key` must not leave the host.

## Add or replace a secret

1. Add an entry to `secrets/agenix-rules.nix`:

   ```nix
   "my-service.age".publicKeys = [ tianma2 ];
   ```

2. Create the plaintext in `secrets/my-service.nix`. Files matching
   `secrets/*.nix` are gitignored, so this file never enters git. The exact
   format depends on the module that consumes the secret; the agent, for
   example, expects a flat attribute set of strings.

3. Encrypt it, redirecting the plaintext into agenix:

   ```sh
   agenix -e my-service.age < secrets/my-service.nix
   ```

   Do **not** pass `secrets/my-service.age` as the file name while
   `AGENIX_RULES` is set. That produces `secrets/secrets/my-service.age` and an
   `attribute ... missing` error. agenix already knows where `secrets/` is.

   The redirect matters. With stdin redirected, agenix replaces the ciphertext
   without decrypting the old one first, so you can encrypt on a machine that
   does not hold any matching identity. Without the redirect, `agenix -e` opens
   `$EDITOR` and must decrypt the existing file first.

4. Verify that the ciphertext recipients match the rules file:

   ```sh
   agenix -c
   ```

   This check does not decrypt anything and needs no private key.

5. Commit the ciphertext and the rules change, never the plaintext:

   ```sh
   git add secrets/agenix-rules.nix secrets/my-service.age
   git commit -m "add my-service secret"
   ```

Replacing a secret uses the same command. Update `secrets/my-service.nix` and
run step 3 again. Removing an entry from the plaintext file removes it from the
encrypted secret the next time you re-encrypt.

## Check decryption on the target host

On a host that holds the identity, decrypt with the host's SSH key:

```sh
sudo "$(command -v agenix)" -d -i /etc/ssh/ssh_host_ed25519_key agent.age
```

The key is root-only, which is why this needs `sudo`. This prints the plaintext
to your terminal, so only do it on the target host and do not paste the output
into a ticket or chat.

## Let a friend or another host decrypt

To grant access:

1. Add the friend's public key to the `publicKeys` list for the secret:

   ```nix
   "agent.age".publicKeys = [ tianma2 friend ];
   ```

2. Rekey the ciphertexts. `agenix -r` decrypts each secret and re-encrypts it
   to the new recipient list, so it needs an identity that can decrypt the
   current files:

   ```sh
   agenix -r
   ```

3. Commit the changed `.age` files.

The friend keeps their private key. You never need to see it, and you never
copy it into this repository.

If your friend only needs to **encrypt** secrets for you, they need only your
public recipient. They do not need a key pair of their own, and no rekey is
required. If they need to **decrypt**, add their public key and rekey as above.

## Protecting the private key

- The SSH host key is generated by `sshd` and is already root-only. It does not
  belong in this repository, a backup in git, or a chat message.
- If you prefer a dedicated age identity, generate one with:

  ```sh
  age-keygen -o ~/.config/age/keys.txt
  chmod 600 ~/.config/age/keys.txt
  age-keygen -y ~/.config/age/keys.txt   # prints the public recipient
  ```

  Back the file up offline. Losing it means losing every secret encrypted only
  to that recipient.
- `secrets/identity.age` is a legacy native-age private key kept as an offline
  backup only. Do not start using it as a daily identity.
- If a private key is compromised, remove its recipient from the rules file,
  rekey with a key you still control, rotate every affected secret at the
  source, and redeploy. Re-encrypting alone does not make an exposed value safe.

## Sharing this workflow with friends

If a friend wants the same setup in their own repository:

- They add their machine's public key to their own rules file.
- They encrypt with `agenix -e name.age < plaintext.nix`.
- They commit only `name.age` and the rules file.
- They decrypt on their machine with `agenix -d -i <their-private-key>`.

If they are only helping you encrypt, give them the recipient from
`secrets/agenix-rules.nix`. They do not need an identity, and they cannot read
anything back.

(secrets-troubleshooting)=

## Troubleshooting

| Symptom | Cause | Fix |
| ------- | ----- | --- |
| `agenix needs a rules file` | `AGENIX_RULES` is unset and the current directory is not `secrets/` or a descendant. | Enter the dev shell, or from the repository root run `export AGENIX_RULES="$PWD/secrets/agenix-rules.nix"`. |
| `attribute '"secrets/agent.age"' missing` | The rules file names secrets relative to itself; `secrets/agent.age` becomes `secrets/secrets/agent.age`. | Use the bare name: `agenix -e agent.age`. |
| `no identity matched any of the recipients` | Interactive editing tried to decrypt the existing ciphertext, but this machine has no matching private key. | Pipe the plaintext in (`< secrets/agent.nix`), or pass the right key with `-i`. |
| `agenix: command not found` | The dev shell is not loaded. | Run `direnv allow` or `nix develop`. |
| `permission denied` reading `/etc/ssh/ssh_host_ed25519_key` | The SSH host key is root-only. | Run the command with `sudo`, or use an identity you own. |
| `agenix -c` reports a recipient mismatch | A key was added to or removed from the rules file without rekeying. | Run `agenix -r` with an identity that can decrypt the current files. |
| A file is written under `secrets/secrets/` | The secret name already includes the directory while `AGENIX_RULES` points at that directory. | Use the bare file name, or unset `AGENIX_RULES` and run from `secrets/`. |

## Never commit plaintext

- Keep `secrets/*.nix` gitignored. Do not add exceptions for secret values.
- Never put a secret value in a tracked Nix module or in `flake.nix`.
- Do not paste secrets into shell history, issue trackers, or chat. If one is
  exposed, rotate it at the source before doing anything else.
