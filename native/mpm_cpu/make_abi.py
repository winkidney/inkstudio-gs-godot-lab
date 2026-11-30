"""Emit only the ABI constants needed by the Soft Things GDExtension."""

import json
import sys
from pathlib import Path

api = json.loads(Path(sys.argv[1]).read_text())
header = api["header"]
if header["version_major"] != 4 or header["version_minor"] != 7 or header["precision"] != "single":
    sys.exit("Build with the single-precision Godot 4.7 executable used for the render benchmark.")

sizes = next(config["sizes"] for config in api["builtin_class_sizes"] if config["build_configuration"] == "float_64")
sizes = {item["name"]: item["size"] for item in sizes}
types = {item["name"]: item for item in api["builtin_classes"]}
object_type = next(item for item in api["classes"] if item["name"] == "Object")
usage = next(item["values"] for item in api["global_enums"] if item["name"] == "PropertyUsageFlags")


def method_hash(type_info, name):
    return next(method["hash"] for method in type_info["methods"] if method["name"] == name)


constants = {
    "string_size": sizes["String"],
    "string_name_size": sizes["StringName"],
    "vector_size": sizes["Vector3"],
    "float_array_size": sizes["PackedFloat32Array"],
    "int_array_size": sizes["PackedInt32Array"],
    "float_array_size_hash": method_hash(types["PackedFloat32Array"], "size"),
    "int_array_size_hash": method_hash(types["PackedInt32Array"], "size"),
    "float_array_resize_hash": method_hash(types["PackedFloat32Array"], "resize"),
    "notification_hash": method_hash(object_type, "notification"),
    "notification_postinitialize": next(value["value"] for value in object_type["constants"]
                                       if value["name"] == "NOTIFICATION_POSTINITIALIZE"),
    "property_usage_default": next(value["value"] for value in usage if value["name"] == "PROPERTY_USAGE_DEFAULT"),
}
print("#pragma once\n\n#include <cstdint>\n\nnamespace ink_abi {")
for key, value in constants.items():
    print(f"inline constexpr std::uint32_t {key} = {value}U;")
print("} // namespace ink_abi")
