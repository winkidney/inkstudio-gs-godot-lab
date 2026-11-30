#include <gdextension_interface.h>

#include "burn_presenter.hpp"
#include "mpm_abi.hpp"
#include "mpm_solver.hpp"

#include <array>
#include <cstddef>
#include <cstdint>
#include <initializer_list>
#include <algorithm>
#include <span>

namespace {

struct Api {
	GDExtensionClassLibraryPtr library;
	GDExtensionInterfaceVariantGetType variant_type;
	GDExtensionInterfaceVariantDestroy variant_destroy;
	GDExtensionInterfaceGetVariantFromTypeConstructor from_type;
	GDExtensionInterfaceGetVariantToTypeConstructor to_type;
	GDExtensionInterfaceVariantGetPtrConstructor construct;
	GDExtensionInterfaceVariantGetPtrDestructor destroy;
	GDExtensionInterfaceVariantGetPtrBuiltinMethod builtin_method;
	GDExtensionInterfaceStringNameNewWithLatin1Chars make_name;
	GDExtensionInterfacePackedFloat32ArrayOperatorIndex float_write;
	GDExtensionInterfacePackedFloat32ArrayOperatorIndexConst float_read;
	GDExtensionInterfacePackedInt32ArrayOperatorIndexConst int_read;
	GDExtensionInterfaceClassdbRegisterExtensionClass6 register_class;
	GDExtensionInterfaceClassdbUnregisterExtensionClass unregister_class;
	GDExtensionInterfaceClassdbRegisterExtensionClassMethod register_method;
	GDExtensionInterfaceClassdbConstructObject3 new_object;
	GDExtensionInterfaceObjectSetInstance set_instance;
	GDExtensionInterfaceClassdbGetMethodBind get_method_bind;
	GDExtensionInterfaceObjectMethodBindPtrcall ptrcall;
};
Api api{};

constexpr char class_name[] = "InkMpmCpuState";
constexpr char burn_class_name[] = "InkBurnPresenter";
constexpr auto name_type = GDEXTENSION_VARIANT_TYPE_STRING_NAME;
constexpr auto float_array = GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY;
constexpr auto int_array = GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY;
constexpr auto vector_type = GDEXTENSION_VARIANT_TYPE_VECTOR3;
constexpr auto int_type = GDEXTENSION_VARIANT_TYPE_INT;
constexpr auto number_type = GDEXTENSION_VARIANT_TYPE_FLOAT;
constexpr auto bool_type = GDEXTENSION_VARIANT_TYPE_BOOL;
constexpr auto nil_type = GDEXTENSION_VARIANT_TYPE_NIL;

template <GDExtensionVariantType Type, std::size_t Size>
class Value {
public:
	Value() { api.construct(Type, 0)(data(), nullptr); }
	explicit Value(GDExtensionConstVariantPtr v) {
		api.to_type(Type)(data(), const_cast<GDExtensionVariantPtr>(v));
	}
	explicit Value(const char *name) {
		static_assert(Type == name_type);
		api.make_name(data(), name, false);
	}
	~Value() { api.destroy(Type)(data()); }
	Value(const Value &) = delete;
	Value &operator=(const Value &) = delete;
	void *data() { return storage_; }

private:
	alignas(std::max_align_t) std::byte storage_[Size];
};

using Name = Value<name_type, ink_abi::string_name_size>;
using String = Value<GDEXTENSION_VARIANT_TYPE_STRING, ink_abi::string_size>;
using Floats = Value<float_array, ink_abi::float_array_size>;
using Ints = Value<int_array, ink_abi::int_array_size>;
static_assert(ink_abi::vector_size == 3 * sizeof(float));

GDExtensionPtrBuiltInMethod size_f, size_i, resize_f;
GDExtensionMethodBindPtr notification;

template <typename T, typename Array, typename Index>
std::span<const T> span_from(Array &array, GDExtensionPtrBuiltInMethod size_fn, Index index) {
	int64_t size = 0;
	size_fn(array.data(), nullptr, &size, 0);
	return size > 0
			? std::span<const T>(index(array.data(), 0), static_cast<std::size_t>(size))
			: std::span<const T>();
}

void return_as(GDExtensionVariantPtr result, GDExtensionVariantType type, void *value) {
	api.variant_destroy(result);
	api.from_type(type)(result, value);
}

ink::Vector vector_from(GDExtensionConstVariantPtr v) {
	std::array<float, 3> coords{};
	api.to_type(vector_type)(coords.data(), const_cast<GDExtensionVariantPtr>(v));
	return {coords[0], coords[1], coords[2]};
}

template <typename T, GDExtensionVariantType Type>
T scalar_from(GDExtensionConstVariantPtr v) {
	T result{};
	api.to_type(Type)(&result, const_cast<GDExtensionVariantPtr>(v));
	return result;
}

template <typename Fn>
void return_rows(GDExtensionVariantPtr result, int64_t count, Fn write) {
	Floats rows;
	if (count > 0) {
		const GDExtensionConstTypePtr size_args[]{&count};
		int64_t resize_result = 0;
		resize_f(rows.data(), size_args, &resize_result, 1);
		if (resize_result == 0) write(api.float_write(rows.data(), 0));
	}
	return_as(result, float_array, rows.data());
}

bool check_args(const GDExtensionConstVariantPtr *args, int64_t count,
		std::initializer_list<GDExtensionVariantType> types, GDExtensionCallError *error) {
	const auto expected_count = static_cast<int32_t>(types.size());
	if (count != expected_count) {
		error->error = count > expected_count ? GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS;
		error->expected = expected_count;
		return false;
	}
	int n = 0;
	for (GDExtensionVariantType type : types) {
		if (api.variant_type(args[n]) != type) {
			error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
			error->argument = n;
			error->expected = type;
			return false;
		}
		++n;
	}
	*error = {};
	return true;
}

void configure(void *, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		int64_t count, GDExtensionVariantPtr result, GDExtensionCallError *error) {
	if (!check_args(args, count, {float_array, int_array, float_array}, error)) {
		return;
	}
	Floats rows(args[0]), solid(args[2]);
	Ints kinds(args[1]);
	GDExtensionBool accepted = static_cast<ink::MpmSolver *>(instance)->configure(
			span_from<float>(rows, size_f, api.float_read),
			span_from<int32_t>(kinds, size_i, api.int_read),
			span_from<float>(solid, size_f, api.float_read));
	return_as(result, bool_type, &accepted);
}

void step_tick(void *, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		int64_t count, GDExtensionVariantPtr result, GDExtensionCallError *error) {
	if (check_args(args, count, {vector_type, vector_type}, error)) {
		GDExtensionBool ran = static_cast<ink::MpmSolver *>(instance)->step_tick(vector_from(args[0]), vector_from(args[1]));
		return_as(result, bool_type, &ran);
	}
}

void poke(void *, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		int64_t count, GDExtensionVariantPtr result, GDExtensionCallError *error) {
	if (check_args(args, count, {vector_type, vector_type}, error)) {
		int64_t affected = static_cast<ink::MpmSolver *>(instance)->poke(vector_from(args[0]), vector_from(args[1]));
		return_as(result, int_type, &affected);
	}
}

void read_rows(void *, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		int64_t count, GDExtensionVariantPtr result, GDExtensionCallError *error) {
	if (!check_args(args, count, {}, error)) {
		return;
	}
	auto *solver = static_cast<ink::MpmSolver *>(instance);
	return_rows(result, solver->row_float_count(), [&](float *out) { solver->write_rows(out); });
}

void burn_configure(void *, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		int64_t count, GDExtensionVariantPtr result, GDExtensionCallError *error) {
	if (!check_args(args, count, {float_array, float_array, float_array}, error)) return;
	Floats authored(args[0]), ground(args[1]), obstacle(args[2]);
	GDExtensionBool ok = static_cast<ink::BurnPresenter *>(instance)->configure(
			span_from<float>(authored, size_f, api.float_read), span_from<float>(ground, size_f, api.float_read),
			span_from<float>(obstacle, size_f, api.float_read));
	return_as(result, bool_type, &ok);
}

void burn_advance(void *, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		int64_t count, GDExtensionVariantPtr result, GDExtensionCallError *error) {
	if (!check_args(args, count, {int_type, int_array}, error)) return;
	Ints data(args[1]);
	GDExtensionBool ok = static_cast<ink::BurnPresenter *>(instance)->advance(
			scalar_from<int64_t, int_type>(args[0]), span_from<int32_t>(data, size_i, api.int_read));
	return_as(result, bool_type, &ok);
}

void burn_ingest(void *, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		int64_t count, GDExtensionVariantPtr result, GDExtensionCallError *error) {
	if (!check_args(args, count, {int_array}, error)) return;
	Ints data(args[0]);
	GDExtensionBool ok = static_cast<ink::BurnPresenter *>(instance)->ingest(span_from<int32_t>(data, size_i, api.int_read));
	return_as(result, bool_type, &ok);
}

void burn_draw(void *, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		int64_t count, GDExtensionVariantPtr result, GDExtensionCallError *error) {
	if (!check_args(args, count, {bool_type, vector_type}, error)) return;
	auto *presenter = static_cast<ink::BurnPresenter *>(instance);
	const bool soft = scalar_from<GDExtensionBool, bool_type>(args[0]);
	const ink::Vector back = vector_from(args[1]);
	return_rows(result, presenter->draw_count(soft) * 20, [&](float *out) { presenter->write_draw(out, soft, back); });
}

void burn_pick(void *, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		int64_t count, GDExtensionVariantPtr result, GDExtensionCallError *error) {
	if (!check_args(args, count, {vector_type, vector_type}, error)) return;
	const auto hit = static_cast<ink::BurnPresenter *>(instance)->pick(vector_from(args[0]), vector_from(args[1]));
	return_rows(result, hit.size(), [&](float *out) { std::copy(hit.begin(), hit.end(), out); });
}

void burn_dusk(void *, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		int64_t count, GDExtensionVariantPtr result, GDExtensionCallError *error) {
	if (!check_args(args, count, {}, error)) return;
	double dusk = static_cast<ink::BurnPresenter *>(instance)->dusk();
	return_as(result, number_type, &dusk);
}

void burn_ink_rows(void *, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		int64_t count, GDExtensionVariantPtr result, GDExtensionCallError *error) {
	if (!check_args(args, count, {}, error)) return;
	const auto &r = static_cast<ink::BurnPresenter *>(instance)->ink_rows();
	return_rows(result, r.size(), [&](float *out) { std::copy(r.begin(), r.end(), out); });
}

template <typename T, const char *Label>
GDExtensionObjectPtr create(void *, GDExtensionBool post_initialize) {
	Name parent("RefCounted"), name(Label);
	GDExtensionObjectPtr object = api.new_object(parent.data());
	api.set_instance(object, name.data(), new T);
	if (post_initialize) {
		const int64_t what = ink_abi::notification_postinitialize;
		const GDExtensionBool reversed = false;
		const GDExtensionConstTypePtr notification_args[]{&what, &reversed};
		api.ptrcall(notification, object, notification_args, nullptr);
	}
	return object;
}

template <typename T>
void release(void *, GDExtensionClassInstancePtr instance) {
	delete static_cast<T *>(instance);
}

struct Argument {
	GDExtensionVariantType type;
	const char *name;
};

void method(Name &owner, const char *label, GDExtensionClassMethodCall call, GDExtensionVariantType result,
		std::initializer_list<Argument> args) {
	Name name(label), none("");
	String empty;
	std::array<Name, 3> labels{Name(""), Name(""), Name("")};
	std::array<GDExtensionPropertyInfo, 3> properties{};
	std::array<GDExtensionClassMethodArgumentMetadata, 3> meta{};
	int i = 0;
	for (const Argument &arg : args) {
		api.destroy(name_type)(labels[i].data());
		api.make_name(labels[i].data(), arg.name, false);
		properties[i] = {arg.type, labels[i].data(), none.data(), 0, empty.data(), ink_abi::property_usage_default};
		++i;
	}
	GDExtensionPropertyInfo out{result, none.data(), none.data(), 0, empty.data(), ink_abi::property_usage_default};
	GDExtensionClassMethodInfo info{};
	info.name = name.data();
	info.call_func = call;
	info.method_flags = GDEXTENSION_METHOD_FLAG_NORMAL;
	info.has_return_value = result != nil_type;
	info.return_value_info = &out;
	info.return_value_metadata = result == int_type ? GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64
			: GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
	info.argument_count = static_cast<uint32_t>(args.size());
	info.arguments_info = properties.data();
	info.arguments_metadata = meta.data();
	api.register_method(api.library, owner.data(), &info);
}

void initialize(void *, GDExtensionInitializationLevel level) {
	if (level != GDEXTENSION_INITIALIZATION_SCENE) {
		return;
	}
	Name name(class_name), parent("RefCounted"), size_name("size"), resize_name("resize");
	Name object("Object"), notification_name("notification");
	size_f = api.builtin_method(float_array, size_name.data(), ink_abi::float_array_size_hash);
	size_i = api.builtin_method(int_array, size_name.data(), ink_abi::int_array_size_hash);
	resize_f = api.builtin_method(float_array, resize_name.data(), ink_abi::float_array_resize_hash);
	notification = api.get_method_bind(object.data(), notification_name.data(), ink_abi::notification_hash);
	GDExtensionClassCreationInfo6 creation{};
	creation.is_exposed = true;
	creation.create_instance_func = create<ink::MpmSolver, class_name>;
	creation.free_instance_func = release<ink::MpmSolver>;
	api.register_class(api.library, name.data(), parent.data(), &creation);
	method(name, "configure", configure, bool_type, {{float_array, "rows"}, {int_array, "kinds"}, {float_array, "solid"}});
	method(name, "step_tick", step_tick, bool_type, {{vector_type, "ball_center"}, {vector_type, "ball_velocity"}});
	method(name, "read_rows", read_rows, float_array, {});
	method(name, "poke", poke, int_type, {{vector_type, "hit"}, {vector_type, "direction"}});

	Name burn(burn_class_name);
	creation.create_instance_func = create<ink::BurnPresenter, burn_class_name>;
	creation.free_instance_func = release<ink::BurnPresenter>;
	api.register_class(api.library, burn.data(), parent.data(), &creation);
	method(burn, "configure", burn_configure, bool_type, {{float_array, "authored"}, {float_array, "ground"}, {float_array, "obstacle"}});
	method(burn, "advance", burn_advance, bool_type, {{int_type, "tick"}, {int_array, "changes"}});
	method(burn, "ingest", burn_ingest, bool_type, {{int_array, "changes"}});
	method(burn, "draw_rows", burn_draw, float_array, {{bool_type, "soft"}, {vector_type, "back"}});
	method(burn, "pick", burn_pick, float_array, {{vector_type, "origin"}, {vector_type, "direction"}});
	method(burn, "dusk", burn_dusk, number_type, {});
	method(burn, "ink_rows", burn_ink_rows, float_array, {});
}

void deinitialize(void *, GDExtensionInitializationLevel level) {
	if (level == GDEXTENSION_INITIALIZATION_SCENE) {
		Name name(class_name), burn(burn_class_name);
		api.unregister_class(api.library, burn.data());
		api.unregister_class(api.library, name.data());
	}
}

} // namespace

extern "C" __attribute__((visibility("default"))) GDExtensionBool ink_mpm_cpu_init(
		GDExtensionInterfaceGetProcAddress get, GDExtensionClassLibraryPtr library, GDExtensionInitialization *out) {
	api.library = library;
#define INK_LOAD(member, symbol) \
	api.member = reinterpret_cast<decltype(api.member)>(get(symbol)); \
	if (!api.member) { return false; }
	INK_LOAD(variant_type, "variant_get_type")
	INK_LOAD(variant_destroy, "variant_destroy")
	INK_LOAD(from_type, "get_variant_from_type_constructor")
	INK_LOAD(to_type, "get_variant_to_type_constructor")
	INK_LOAD(construct, "variant_get_ptr_constructor")
	INK_LOAD(destroy, "variant_get_ptr_destructor")
	INK_LOAD(builtin_method, "variant_get_ptr_builtin_method")
	INK_LOAD(make_name, "string_name_new_with_latin1_chars")
	INK_LOAD(float_write, "packed_float32_array_operator_index")
	INK_LOAD(float_read, "packed_float32_array_operator_index_const")
	INK_LOAD(int_read, "packed_int32_array_operator_index_const")
	INK_LOAD(register_class, "classdb_register_extension_class6")
	INK_LOAD(unregister_class, "classdb_unregister_extension_class")
	INK_LOAD(register_method, "classdb_register_extension_class_method")
	INK_LOAD(new_object, "classdb_construct_object3")
	INK_LOAD(set_instance, "object_set_instance")
	INK_LOAD(get_method_bind, "classdb_get_method_bind")
	INK_LOAD(ptrcall, "object_method_bind_ptrcall")
#undef INK_LOAD
	out->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
	out->userdata = nullptr;
	out->initialize = initialize;
	out->deinitialize = deinitialize;
	return true;
}
