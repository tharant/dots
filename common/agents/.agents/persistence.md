# Persistence Format Selection Guide

Detailed guidance for choosing the right persistence format per the preferences in `DEFAULT.md`.

## Format Details

### 1. SQLite (`.db`, `.sqlite`, `.sqlite3`)
**Best for**: Agent memory, event logs, metrics, caches, any queryable state
```sql
-- Example schema for agent memory
CREATE TABLE memories (
  id INTEGER PRIMARY KEY,
  key TEXT UNIQUE NOT NULL,
  value TEXT NOT NULL,
  tags TEXT,           -- JSON array
  created_at INTEGER DEFAULT (strftime('%s','now')),
  updated_at INTEGER DEFAULT (strftime('%s','now'))
);
CREATE INDEX idx_memories_key ON memories(key);
CREATE INDEX idx_memories_tags ON memories(tags);
```

**Libraries**: `sqlite3` (stdlib), `better-sqlite3` (Node), `sqlite-utils` (CLI)

### 2. JSON (`.json`, `.jsonc`)
**Best for**: Config files, API responses, inter-agent messages, export/import
```json
{
  "version": 1,
  "agent": "researcher",
  "settings": {
    "max_depth": 3,
    "sources": ["web", "local"]
  }
}
```

**Notes**: Use JSONC (with comments) for config files humans edit

### 3. RC Files (`.rc`, `.bashrc`, `.zshrc`, `.*rc`)
**Best for**: Shell configuration, environment setup, tool defaults
```bash
# .myagentrc
export AGENT_MAX_TOKENS=4096
export AGENT_DEFAULT_MODEL="gpt-4"
```

### 4. INI (`.ini`, `.cfg`, `.conf`)
**Best for**: Sectioned config, legacy tools, systemd units
```ini
[database]
host = localhost
port = 5432

[agent]
name = researcher
timeout = 30
```

### 5. XML (`.xml`, `.plist`, `.config`)
**Best for**: Legacy enterprise, Maven/Gradle, plist, SOAP
```xml
<config>
  <agent name="researcher">
    <setting key="max_depth">3</setting>
  </agent>
</config>
```

### 6. YAML (`.yaml`, `.yml`) — **Avoid**
**Only when**: GitHub Actions, GitLab CI, Kubernetes, Docker Compose, Ansible require it
```yaml
# If forced to use YAML, generate from JSON:
# json2yaml config.json > config.yaml
```

## Migration Strategy

If you encounter existing yaml config:
1. Read it with a yaml parser
2. Write equivalent json/sqlite
3. Add a build step to regenerate yaml if downstream needs it
4. Document the canonical source (json/sqlite)

## Quick Decision Tree

```
Need to query/filter/aggregate? → SQLite
Need human-editable config? → JSON (or JSONC)
Shell/tool dotfile? → RC
Legacy sectioned config? → INI
Enterprise/Java/legacy interop? → XML
External tool demands YAML? → Generate from JSON
```