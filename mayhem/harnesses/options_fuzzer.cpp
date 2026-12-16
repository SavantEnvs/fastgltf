// Parse a glTF/GLB document with fuzzer-chosen Extensions, Options and Category masks.
// Layout: bytes [0,8) Extensions mask, [8,12) Options, [12,16) Category, rest = document.
// LoadExternalBuffers/LoadExternalImages are masked out: they read files the document
// names, relative to the working directory, which would make results depend on the
// host's files; file_fuzzer covers them with a controlled directory.
// Inputs shorter than the 16-byte header are rejected.
#include <cstdint>
#include <cstring>

#include <fastgltf/core.hpp>

namespace {
void noopExtras(std::string_view, std::size_t, fastgltf::Category, void*) {}
}

extern "C" int LLVMFuzzerTestOneInput(const std::uint8_t* data, std::size_t size) {
	if (size < 16)
		return -1;
	std::uint64_t ext;
	std::uint32_t opt, cat;
	std::memcpy(&ext, data, 8);
	std::memcpy(&opt, data + 8, 4);
	std::memcpy(&cat, data + 12, 4);
	auto options = static_cast<fastgltf::Options>(opt) &
		~(fastgltf::Options::LoadExternalBuffers | fastgltf::Options::LoadExternalImages);

	auto buffer = fastgltf::GltfDataBuffer::FromBytes(reinterpret_cast<const std::byte*>(data + 16), size - 16);
	if (buffer.error() != fastgltf::Error::None)
		return 0;
	fastgltf::Parser parser(static_cast<fastgltf::Extensions>(ext));
	if (cat & 1u)
		parser.setExtrasParseCallback(noopExtras);
	auto asset = parser.loadGltf(buffer.get(), {}, options, static_cast<fastgltf::Category>(cat));
	if (asset.error() == fastgltf::Error::None)
		(void)fastgltf::validate(asset.get());
	return 0;
}
