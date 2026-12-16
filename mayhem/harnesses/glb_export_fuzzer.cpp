// Parse a glTF/GLB document, export it as GLB (Exporter::writeGltfBinary) and
// as pretty-printed JSON, then parse the GLB output back with loadGltfBinary.
// The reparse is exercised for memory-safety/UB only: fastgltf does not document
// that every exported asset re-parses without error, so its result is not asserted.
#include <cstdint>

#include <fastgltf/core.hpp>

extern "C" int LLVMFuzzerTestOneInput(const std::uint8_t* data, std::size_t size) {
	auto buffer = fastgltf::GltfDataBuffer::FromBytes(reinterpret_cast<const std::byte*>(data), size);
	if (buffer.error() != fastgltf::Error::None)
		return 0;
	constexpr auto options = fastgltf::Options::AllowDouble |
		fastgltf::Options::DecomposeNodeMatrices | fastgltf::Options::GenerateMeshIndices;
	constexpr auto all = ~fastgltf::Extensions::None;
	auto asset = fastgltf::Parser(all).loadGltf(buffer.get(), {}, options);
	if (asset.error() != fastgltf::Error::None)
		return 0;

	(void)fastgltf::Exporter().writeGltfJson(asset.get(),
		fastgltf::ExportOptions::ValidateAsset | fastgltf::ExportOptions::PrettyPrintJson);

	auto glb = fastgltf::Exporter().writeGltfBinary(asset.get(), fastgltf::ExportOptions::ValidateAsset);
	if (glb.error() != fastgltf::Error::None)
		return 0;

	auto out = fastgltf::GltfDataBuffer::FromBytes(glb->output.data(), glb->output.size());
	if (out.error() != fastgltf::Error::None)
		return 0;
	(void)fastgltf::Parser(all).loadGltfBinary(out.get(), {}, options);
	return 0;
}
