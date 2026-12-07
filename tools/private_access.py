"""Identify direct reads, writes and calls of another script's private members."""
from collections import defaultdict
from pathlib import Path

from gdtoolkit.parser import parser
from lark import Tree
from lark.exceptions import UnexpectedInput


# Explicit calls of Godot's lifecycle hooks in a test aren't project-private APIs.
ENGINE_HOOKS = {
    "_init", "_ready", "_process", "_physics_process", "_enter_tree", "_exit_tree",
    "_notification", "_draw", "_input", "_unhandled_input", "_unhandled_key_input", "_gui_input",
}


def member_owners():
    """Only class members count. Local variables and Dictionary keys aren't declarations."""
    owners = defaultdict(set)
    for folder in ("scripts", "tests"):
        for path in Path(folder).rglob("*.gd"):
            try:
                tree = parser.parse(path.read_text())
            except UnexpectedInput as error:
                raise ValueError(f"{path}:{error.line}: cannot inventory GDScript members") from error
            for node in tree.iter_subtrees():
                if node.data in {"func_header", "abstract_func_header", "signal_stmt"}:
                    name = node.children[0]
                elif node.data in {"class_var_stmt", "const_stmt"}:
                    name = node.children[0].children[0]
                else:
                    continue
                if name.startswith("_") and name not in ENGINE_HOOKS:
                    owners[str(name)].add(path)
    return owners


def private_accesses(path, source, owners):
    tree = parser.parse(source, gather_metadata=True)
    own_names = {"self", "super"}
    own_names.update(node.children[0] for node in tree.find_data("classname_stmt"))
    own_names.update(node.children[1] for node in tree.find_data("classname_extends_stmt"))
    uses = defaultdict(list)
    for node in tree.find_data("getattr"):
        receiver = node.children[0]
        while isinstance(receiver, Tree) and receiver.data == "par_expr":
            receiver = receiver.children[0]
        # gdtoolkit represents a.b.c as one chain. In self.boat._turn the
        # receiver of _turn is the boat, even though the chain starts at self.
        for index, name in enumerate(node.children[2::2]):
            if index == 0 and isinstance(receiver, str) and receiver in own_names:
                continue
            if owners.get(name, set()).difference({path}):
                uses[str(name)].append(name.line)
    return uses


def check_private_access(changes):
    """The merge base is the per-caller, per-member allowance; reductions retire on merge."""
    changes = [(path, before) for path, before in changes if path.parts[0] in ("scripts", "tests")]
    if not changes:
        return []
    try:
        owners = member_owners()
    except ValueError as error:
        return [str(error)]
    findings = []
    for path, before in changes:
        current = private_accesses(path, path.read_text(), owners)
        try:
            previous = private_accesses(path, before, owners) if before else {}
        except UnexpectedInput:
            # No trustworthy allowance exists for a previously unparseable script.
            previous = {}
        for member, lines in sorted(current.items()):
            allowed = len(previous.get(member, []))
            if len(lines) > allowed:
                findings.append(
                    f"{path}:{min(lines)}: cross-script private access {member} "
                    f"increased from {allowed} to {len(lines)}"
                )
    return findings
