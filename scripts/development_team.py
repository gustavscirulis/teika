"""Find an unambiguous team for local Debug builds using public certificate metadata."""
import re
import subprocess


def teams():
    identities = subprocess.check_output(
        ["security", "find-identity", "-v", "-p", "codesigning"], text=True, timeout=5)
    valid = set(re.findall(r'([A-F0-9]{40}) "Apple Development:', identities))
    if not valid:
        return
    certificates = subprocess.check_output(
        ["security", "find-certificate", "-a", "-c", "Apple Development", "-p"],
        text=True, timeout=5)
    for pem in re.findall(r"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----",
                          certificates, re.DOTALL):
        details = subprocess.check_output(
            ["openssl", "x509", "-noout", "-fingerprint", "-sha1", "-subject",
             "-nameopt", "multiline"], input=pem + "\n", text=True, timeout=5)
        fingerprint = details.splitlines()[0].split("=")[-1].replace(":", "")
        team = re.search(r"^\s*organizationalUnitName\s*=\s*([A-Z0-9]{10})$", details, re.M)
        if fingerprint in valid and team:
            yield team.group(1)


if __name__ == "__main__":
    try:
        candidates = set(teams())
    except (OSError, subprocess.SubprocessError):
        candidates = set()
    if len(candidates) == 1:
        print(candidates.pop())
