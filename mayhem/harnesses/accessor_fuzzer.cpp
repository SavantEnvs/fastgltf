// Parse a glTF/GLB document, validate it, then read every accessor through the
// tools.hpp readers (iterateAccessor / copyFromAccessor / getAccessorElement) and
// walk every scene with iterateSceneNodes.
//
// Preconditions taken from the library's own contract (include/fastgltf/tools.hpp):
// the readers do no bounds checking of their own and expect a validated asset
// (fastgltf::validate + validateAccessorBounds), and DefaultBufferDataAdapter
// asserts on buffers whose data was not loaded (only Array/Vector/ByteView sources
// carry bytes). Accessors that do not meet that contract are skipped.
#include <cstdint>
#include <vector>

#include <fastgltf/core.hpp>
#include <fastgltf/tools.hpp>

namespace {
bool bufferLoaded(const fastgltf::Asset& asset, std::size_t bufferViewIdx) {
	if (bufferViewIdx >= asset.bufferViews.size())
		return false;
	auto bi = asset.bufferViews[bufferViewIdx].bufferIndex;
	if (bi >= asset.buffers.size())
		return false;
	const auto& d = asset.buffers[bi].data;
	return std::holds_alternative<fastgltf::sources::Array>(d) ||
		std::holds_alternative<fastgltf::sources::Vector>(d) ||
		std::holds_alternative<fastgltf::sources::ByteView>(d);
}

bool accessorReadable(const fastgltf::Asset& asset, const fastgltf::Accessor& acc) {
	if (acc.bufferViewIndex && !bufferLoaded(asset, *acc.bufferViewIndex))
		return false;
	if (acc.sparse && acc.sparse->count > 0) {
		if (!bufferLoaded(asset, acc.sparse->indicesBufferView) ||
			!bufferLoaded(asset, acc.sparse->valuesBufferView))
			return false;
	}
	return fastgltf::validateAccessorBounds(asset, acc) == fastgltf::Error::None;
}

template <typename T>
void readAll(const fastgltf::Asset& asset, const fastgltf::Accessor& acc, volatile float& sink) {
	fastgltf::iterateAccessor<T>(asset, acc, [&](auto&&) { sink = sink + 1.0f; });
	if (acc.count > 0 && acc.count < (1u << 20)) {
		std::vector<T> out(acc.count);
		fastgltf::copyFromAccessor<T>(asset, acc, out.data());
		(void)fastgltf::getAccessorElement<T>(asset, acc, 0);
		(void)fastgltf::getAccessorElement<T>(asset, acc, acc.count - 1);
	}
}
} // namespace

extern "C" int LLVMFuzzerTestOneInput(const std::uint8_t* data, std::size_t size) {
	auto buffer = fastgltf::GltfDataBuffer::FromBytes(reinterpret_cast<const std::byte*>(data), size);
	if (buffer.error() != fastgltf::Error::None)
		return 0;
	constexpr auto options = fastgltf::Options::AllowDouble |
		fastgltf::Options::DecomposeNodeMatrices | fastgltf::Options::GenerateMeshIndices;
	auto asset = fastgltf::Parser(~fastgltf::Extensions::None).loadGltf(buffer.get(), {}, options);
	if (asset.error() != fastgltf::Error::None)
		return 0;
	if (fastgltf::validate(asset.get()) != fastgltf::Error::None)
		return 0;

	volatile float sink = 0;
	for (const auto& acc : asset->accessors) {
		if (!accessorReadable(asset.get(), acc))
			continue;
		switch (acc.type) {
			case fastgltf::AccessorType::Scalar: readAll<float>(asset.get(), acc, sink); break;
			case fastgltf::AccessorType::Vec2: readAll<fastgltf::math::fvec2>(asset.get(), acc, sink); break;
			case fastgltf::AccessorType::Vec3: readAll<fastgltf::math::fvec3>(asset.get(), acc, sink); break;
			case fastgltf::AccessorType::Vec4: readAll<fastgltf::math::fvec4>(asset.get(), acc, sink); break;
			case fastgltf::AccessorType::Mat2: readAll<fastgltf::math::fmat2x2>(asset.get(), acc, sink); break;
			case fastgltf::AccessorType::Mat3: readAll<fastgltf::math::fmat3x3>(asset.get(), acc, sink); break;
			case fastgltf::AccessorType::Mat4: readAll<fastgltf::math::fmat4x4>(asset.get(), acc, sink); break;
			default: break;
		}
	}
	for (std::size_t i = 0; i < asset->scenes.size(); ++i) {
		fastgltf::iterateSceneNodes(asset.get(), i, fastgltf::math::fmat4x4(),
			[&](fastgltf::Node&, const fastgltf::math::fmat4x4& m) { sink = sink + m[0][0]; });
	}
	return 0;
}
