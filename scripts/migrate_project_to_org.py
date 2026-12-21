#!/usr/bin/env python3
"""
Move a GitHub Project (v2) from a personal account to an organization.

GitHub cannot transfer a project between owners, so this script:
  1. copies the project into the organization (views, fields, iterations,
     workflows) with the copyProjectV2 API, or reuses a copy you already made;
  2. checks that every iteration of the old project exists in the new one;
  3. adds every issue / pull request again and recreates the draft issues;
  4. copies each item's field values (Status, iteration, single select,
     text, number, date), its position on the board and its archived state;
  5. links the new project to the repository;
  6. optionally closes the old project (--close-source).

Requirements: GitHub CLI (`gh`) logged in with the `project` scope:
    gh auth refresh -s project

Usage:
    python3 scripts/migrate_project_to_org.py --source-number 1 --dry-run
    python3 scripts/migrate_project_to_org.py --source-number 1

Re-running with --target-number N continues on an existing copy: issues and
pull requests already in it are not duplicated, nor are drafts with the same
title.
"""

import argparse
import json
import subprocess
import sys
import time

MANAGED_TYPES = {"TEXT", "NUMBER", "DATE", "SINGLE_SELECT", "ITERATION"}


# --------------------------------------------------------------------------
# GraphQL helper
# --------------------------------------------------------------------------

def gql(query, variables=None, retries=5):
    payload = json.dumps({"query": query, "variables": variables or {}})
    for attempt in range(retries):
        proc = subprocess.run(
            ["gh", "api", "graphql", "--input", "-"],
            input=payload, capture_output=True, text=True,
        )
        out = proc.stdout.strip()
        data = None
        if out:
            try:
                data = json.loads(out)
            except ValueError:
                data = None
        errors = (data or {}).get("errors") or []
        msg = " ".join(e.get("message", "") for e in errors) + proc.stderr
        if proc.returncode == 0 and not errors:
            return data["data"]
        if "rate limit" in msg.lower() and attempt < retries - 1:
            wait = 30 * (attempt + 1)
            print("  rate limit, retrying in %ds..." % wait, file=sys.stderr)
            time.sleep(wait)
            continue
        raise RuntimeError(msg.strip() or out or "gh api graphql failed")
    raise RuntimeError("gh api graphql failed after retries")


FIELDS_FRAGMENT = """
fields(first: 100) {
  nodes {
    __typename
    ... on ProjectV2FieldCommon { id name dataType }
    ... on ProjectV2SingleSelectField { options { id name } }
    ... on ProjectV2IterationField {
      configuration {
        startDate duration
        iterations { id title startDate duration }
        completedIterations { id title startDate duration }
      }
    }
  }
}
"""

FIELD_REF = "field { ... on ProjectV2FieldCommon { id name } }"

ITEMS_QUERY = """
query($id: ID!, $cursor: String) {
  node(id: $id) {
    ... on ProjectV2 {
      items(first: 100, after: $cursor) {
        pageInfo { hasNextPage endCursor }
        nodes {
          id type isArchived
          content {
            __typename
            ... on Issue { id number repository { nameWithOwner } }
            ... on PullRequest { id number repository { nameWithOwner } }
            ... on DraftIssue { id title body assignees(first: 20) { nodes { id } } }
          }
          fieldValues(first: 50) {
            nodes {
              __typename
              ... on ProjectV2ItemFieldTextValue { text %(f)s }
              ... on ProjectV2ItemFieldNumberValue { number %(f)s }
              ... on ProjectV2ItemFieldDateValue { date %(f)s }
              ... on ProjectV2ItemFieldSingleSelectValue { name %(f)s }
              ... on ProjectV2ItemFieldIterationValue { title startDate %(f)s }
            }
          }
        }
      }
    }
  }
}
""" % {"f": FIELD_REF}


def get_project(owner_kind, login, number):
    q = """
    query($login: String!, $number: Int!) {
      %s(login: $login) {
        id
        projectV2(number: $number) {
          id number title url public closed shortDescription readme
          %s
        }
      }
    }
    """ % (owner_kind, FIELDS_FRAGMENT)
    d = gql(q, {"login": login, "number": number})[owner_kind]
    if not d or not d.get("projectV2"):
        sys.exit("Project #%d not found for %s %s" % (number, owner_kind, login))
    return d["id"], d["projectV2"]


def get_project_by_id(pid):
    q = "query($id: ID!) { node(id: $id) { ... on ProjectV2 { id number title url %s } } }" % FIELDS_FRAGMENT
    return gql(q, {"id": pid})["node"]


def get_items(pid):
    items, cursor = [], None
    while True:
        page = gql(ITEMS_QUERY, {"id": pid, "cursor": cursor})["node"]["items"]
        items.extend(page["nodes"])
        if not page["pageInfo"]["hasNextPage"]:
            return items
        cursor = page["pageInfo"]["endCursor"]


def all_iterations(field):
    conf = field.get("configuration") or {}
    return (conf.get("iterations") or []) + (conf.get("completedIterations") or [])


def fields_by_name(project):
    return {f["name"]: f for f in project["fields"]["nodes"] if f.get("name")}


# --------------------------------------------------------------------------
# Steps
# --------------------------------------------------------------------------

def ensure_iterations(src_fields, dst_project, dry_run):
    """Make sure every source iteration exists in the target. Returns warnings."""
    warnings = []
    dst_fields = fields_by_name(dst_project)
    for name, sf in src_fields.items():
        if sf.get("dataType") != "ITERATION":
            continue
        df = dst_fields.get(name)
        if not df:
            warnings.append("Iteration field '%s' is missing in the new project." % name)
            continue
        have = {(i["title"], i["startDate"]) for i in all_iterations(df)}
        missing = [i for i in all_iterations(sf) if (i["title"], i["startDate"]) not in have]
        if not missing:
            continue
        print("  Field '%s': %d iteration(s) missing in the new project: %s"
              % (name, len(missing), ", ".join(i["title"] for i in missing)))
        if dry_run:
            continue
        conf = sf["configuration"]
        its = sorted(all_iterations(sf), key=lambda i: i["startDate"])
        try:
            gql("""
            mutation($p: ID!, $f: ID!, $c: ProjectV2IterationFieldConfigurationInput!) {
              updateProjectV2Field(input: {projectId: $p, fieldId: $f, iterationConfiguration: $c}) {
                projectV2Field { ... on ProjectV2FieldCommon { id } }
              }
            }""", {"p": dst_project["id"], "f": df["id"], "c": {
                "startDate": its[0]["startDate"] if its else conf["startDate"],
                "duration": conf["duration"],
                "iterations": [{"title": i["title"], "startDate": i["startDate"],
                                "duration": i["duration"]} for i in its],
            }})
            print("    recreated the iterations of '%s'." % name)
        except RuntimeError as e:
            warnings.append(
                "Could not recreate iterations of '%s' via API (%s). Add them by hand "
                "in the new project (field settings), then re-run with --target-number."
                % (name, e))
    return warnings


def value_input(sf, df, fv):
    """Build the target `value` input for one source field value, or None."""
    t = sf["dataType"]
    if t == "TEXT":
        return {"text": fv["text"]}
    if t == "NUMBER":
        return {"number": fv["number"]}
    if t == "DATE":
        return {"date": fv["date"]}
    if t == "SINGLE_SELECT":
        for o in df.get("options") or []:
            if o["name"] == fv["name"]:
                return {"singleSelectOptionId": o["id"]}
        return None
    if t == "ITERATION":
        its = all_iterations(df)
        for i in its:
            if i["title"] == fv["title"] and i["startDate"] == fv["startDate"]:
                return {"iterationId": i["id"]}
        for i in its:
            if i["startDate"] == fv["startDate"]:
                return {"iterationId": i["id"]}
        return None
    return None


def content_key(item):
    c = item.get("content") or {}
    if c.get("__typename") in ("Issue", "PullRequest"):
        return ("content", c["id"])
    if c.get("__typename") == "DraftIssue":
        return ("draft", c["title"])
    return None


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--source-user", default="vale21")
    ap.add_argument("--source-number", type=int, required=True,
                    help="number of the old project (in its URL: /users/<user>/projects/<N>)")
    ap.add_argument("--target-org", default="mac-mulator")
    ap.add_argument("--target-number", type=int,
                    help="continue on a project that already exists in the organization")
    ap.add_argument("--repo", default="mac-mulator/mac-mulator",
                    help="repository to link the new project to (owner/name)")
    ap.add_argument("--title", help="title of the new project (default: same as the old one)")
    ap.add_argument("--close-source", action="store_true",
                    help="close the old project when everything succeeded")
    ap.add_argument("--dry-run", action="store_true", help="show what would happen, change nothing")
    args = ap.parse_args()
    dry = args.dry_run

    print("Reading old project #%d of %s..." % (args.source_number, args.source_user))
    _, src = get_project("user", args.source_user, args.source_number)
    src_items = get_items(src["id"])
    src_fields = fields_by_name(src)
    src_field_by_id = {f["id"]: f for f in src_fields.values() if f.get("id")}
    print("  '%s': %d items, %d fields" % (src["title"], len(src_items), len(src_fields)))

    org_id = gql("query($l: String!) { organization(login: $l) { id } }",
                 {"l": args.target_org})["organization"]["id"]
    owner, name = args.repo.split("/", 1)
    repo_id = gql("query($o: String!, $n: String!) { repository(owner: $o, name: $n) { id } }",
                  {"o": owner, "n": name})["repository"]["id"]

    # 1. Copy (or reuse) the project in the organization
    if args.target_number:
        _, dst = get_project("organization", args.target_org, args.target_number)
        print("Using existing project #%d '%s' in %s" % (dst["number"], dst["title"], args.target_org))
    elif dry:
        print("[dry-run] Would copy the project into organization %s" % args.target_org)
        for it in src_items:
            c = it.get("content") or {}
            label = ("#%s %s" % (c.get("number"), c["repository"]["nameWithOwner"])
                     if c.get("number") else "draft '%s'" % c.get("title"))
            vals = ["%s=%s" % (fv["field"]["name"], fv.get("name") or fv.get("title")
                               or fv.get("text") or fv.get("number") or fv.get("date"))
                    for fv in it["fieldValues"]["nodes"]
                    if fv.get("field") and src_field_by_id.get(fv["field"]["id"], {}).get("dataType") in MANAGED_TYPES]
            print("  %s%s  %s" % ("[archived] " if it["isArchived"] else "", label, ", ".join(vals)))
        print("[dry-run] Nothing changed.")
        return
    else:
        title = args.title or src["title"]
        print("Copying the project into %s as '%s'..." % (args.target_org, title))
        new = gql("""
        mutation($o: ID!, $p: ID!, $t: String!) {
          copyProjectV2(input: {ownerId: $o, projectId: $p, title: $t, includeDraftIssues: false}) {
            projectV2 { id number url }
          }
        }""", {"o": org_id, "p": src["id"], "t": title})["copyProjectV2"]["projectV2"]
        print("  created %s" % new["url"])
        upd = {"p": new["id"], "pub": bool(src["public"]),
               "d": src.get("shortDescription") or "", "r": src.get("readme") or ""}
        gql("""mutation($p: ID!, $pub: Boolean!, $d: String!, $r: String!) {
          updateProjectV2(input: {projectId: $p, public: $pub, shortDescription: $d, readme: $r}) { projectV2 { id } }
        }""", upd)
        dst = get_project_by_id(new["id"])

    # 2. Iterations
    warnings = ensure_iterations(src_fields, dst, dry)
    dst = get_project_by_id(dst["id"])
    dst_fields = fields_by_name(dst)

    if dry:
        print("[dry-run] Nothing changed.")
        return

    # 3-4. Items, values, order, archive state
    existing = {}
    for it in get_items(dst["id"]):
        k = content_key(it)
        if k:
            existing[k] = it["id"]

    prev_id = None
    for n, it in enumerate(src_items, 1):
        c = it.get("content") or {}
        kind = c.get("__typename")
        if kind in ("Issue", "PullRequest"):
            label = "%s #%s (%s)" % (kind, c["number"], c["repository"]["nameWithOwner"])
            new_id = existing.get(("content", c["id"])) or gql("""
            mutation($p: ID!, $c: ID!) {
              addProjectV2ItemById(input: {projectId: $p, contentId: $c}) { item { id } }
            }""", {"p": dst["id"], "c": c["id"]})["addProjectV2ItemById"]["item"]["id"]
        elif kind == "DraftIssue":
            label = "draft '%s'" % c["title"]
            new_id = existing.get(("draft", c["title"]))
            if not new_id:
                new_id = gql("""
                mutation($p: ID!, $t: String!, $b: String, $a: [ID!]) {
                  addProjectV2DraftIssue(input: {projectId: $p, title: $t, body: $b, assigneeIds: $a}) {
                    projectItem { id }
                  }
                }""", {"p": dst["id"], "t": c["title"], "b": c.get("body") or "",
                       "a": [a["id"] for a in c["assignees"]["nodes"]]}
                )["addProjectV2DraftIssue"]["projectItem"]["id"]
        else:
            warnings.append("Skipped item %s: content not accessible (%s)." % (it["id"], kind))
            continue
        print("[%d/%d] %s" % (n, len(src_items), label))

        for fv in it["fieldValues"]["nodes"]:
            ref = fv.get("field")
            if not ref:
                continue
            sf = src_field_by_id.get(ref["id"])
            if not sf or sf.get("dataType") not in MANAGED_TYPES:
                continue
            df = dst_fields.get(sf["name"])
            if not df:
                warnings.append("%s: field '%s' missing in the new project." % (label, sf["name"]))
                continue
            val = value_input(sf, df, fv)
            if val is None:
                warnings.append("%s: value '%s' of '%s' not found in the new project."
                                % (label, fv.get("name") or fv.get("title"), sf["name"]))
                continue
            gql("""
            mutation($p: ID!, $i: ID!, $f: ID!, $v: ProjectV2FieldValue!) {
              updateProjectV2ItemFieldValue(input: {projectId: $p, itemId: $i, fieldId: $f, value: $v}) {
                projectV2Item { id }
              }
            }""", {"p": dst["id"], "i": new_id, "f": df["id"], "v": val})

        gql("""
        mutation($p: ID!, $i: ID!, $a: ID) {
          updateProjectV2ItemPosition(input: {projectId: $p, itemId: $i, afterId: $a}) { clientMutationId }
        }""", {"p": dst["id"], "i": new_id, "a": prev_id})
        prev_id = new_id

        if it["isArchived"]:
            gql("""mutation($p: ID!, $i: ID!) {
              archiveProjectV2Item(input: {projectId: $p, itemId: $i}) { item { id } }
            }""", {"p": dst["id"], "i": new_id})

    # 5. Link to the repository
    try:
        gql("""mutation($p: ID!, $r: ID!) {
          linkProjectV2ToRepository(input: {projectId: $p, repositoryId: $r}) { repository { id } }
        }""", {"p": dst["id"], "r": repo_id})
        print("Linked to %s" % args.repo)
    except RuntimeError as e:
        warnings.append("Could not link the project to %s: %s" % (args.repo, e))

    # 6. Close the old project
    if args.close_source and not warnings:
        gql("""mutation($p: ID!) {
          updateProjectV2(input: {projectId: $p, closed: true}) { projectV2 { id } }
        }""", {"p": src["id"]})
        print("Closed the old project.")
    elif args.close_source:
        print("Old project left open because of the warnings below.")

    print("\nDone: %s" % dst["url"])
    if warnings:
        print("\nWarnings (%d):" % len(warnings))
        for w in warnings:
            print("  - " + w)


if __name__ == "__main__":
    try:
        main()
    except RuntimeError as e:
        sys.exit("GitHub API error: %s" % e)
