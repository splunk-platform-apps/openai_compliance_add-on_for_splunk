ADDON_NAME = "openai_compliance_addon_for_splunk"
OPENAI_COMPLIANCE_API_BASE_URL = (
    "https://{base_url}/v1/compliance/workspaces/{workspace_id}"
)
USERS = "users"
PROJECTS = "projects"
GPTS = "gpts"
USER_CANVASES = "users/{user_id}/canvases"
CANVAS_CONTENT = "users/{user_id}/canvas/{textdoc_id}"
LIST_FILES = "logs"
GET_FILE_CONTENT = "logs/{log_file_id}"

# New endpoints (FDSE-3610): Workspace Plugins, Skills and Agent Skills.
CANVASES = "canvases"
PLUGINS = "plugins"
SKILLS = "skills"
AGENT_SKILLS = "agent-skills"

# Central routing table for the "endpoint" dropdown values.
#   method : GET | POST    -> HTTP verb used to call the endpoint
#   paging : after | cursor -> pagination parameter the endpoint expects
#   date   : epoch | iso    -> format of the item "created_at" field
#   mode   : flat | nested  -> flat list vs. nested discovery (e.g. canvases)
# This also acts as an implicit allow-list: any endpoint not present here is
# rejected before any HTTP request is made.
ENDPOINT_REGISTRY = {
    USERS: {"method": "GET", "paging": "after", "date": "epoch", "mode": "flat"},
    GPTS: {"method": "GET", "paging": "after", "date": "epoch", "mode": "flat"},
    PROJECTS: {"method": "GET", "paging": "after", "date": "epoch", "mode": "flat"},
    CANVASES: {"method": "GET", "paging": "after", "date": "epoch", "mode": "nested"},
    PLUGINS: {"method": "GET", "paging": "cursor", "date": "iso", "mode": "flat"},
    SKILLS: {"method": "POST", "paging": "cursor", "date": "epoch", "mode": "flat"},
    AGENT_SKILLS: {
        "method": "POST",
        "paging": "cursor",
        "date": "epoch",
        "mode": "flat",
    },
}

# Default page size requested from the API.
DEFAULT_PAGE_LIMIT = 450
