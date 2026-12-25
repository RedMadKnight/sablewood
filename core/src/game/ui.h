#pragma once
// docs/11_ui.md, 10 M12: the game's UI dialogs (group 46) as control trees, atlas frames by image
// handle (group 44 ptFrame), and tiled styles (group 103). Reading only: layout and drawing are
// the viewer's (our own rules, see docs/10_actors.md M12).

#include <array>
#include <cstdint>
#include <map>
#include <string>
#include <unordered_map>
#include <vector>

#include "../json.h"

namespace sw::game {

class SnoStore;
class Texts;
class TypeDefs;

const int32_t UI_DIALOG_GROUP = 46, TILED_STYLE_GROUP = 103;

// An atlas frame: the texture and the UV rectangle of frame `frame` (handle 0 frames are whole
// textures and are not indexed).
struct UiFrame {
	int32_t texture = -1;
	int32_t frame = -1;
	float u0 = 0, v0 = 0, u1 = 1, v1 = 1;
	int32_t width = 0, height = 0;  // the texture's size
};
using UiFrameIndex = std::unordered_map<uint32_t, UiFrame>;
// The frames of the textures whose name starts with `prefix` ("2D": the 2DUI_* atlases and
// 2DInventory_*; about 4,000 of the 149,335 textures).
UiFrameIndex ui_frame_index(SnoStore &store, const TypeDefs &defs, const std::string &prefix = "2D");

// A control style's fields that the viewer uses, flattened from the hOptional*Fields maps and
// tFont's map, bindable values taken as their value.
struct UiStyle {
	std::string type;                          // "Window", "Text", "StackPanel", "RadioButton", ...
	std::map<std::string, double> num;         // nLeft, nWidth, eHorizontalAnchoring, dwAlpha, dwFontSize, ...
	std::map<std::string, uint32_t> images;    // hImageFrame, hImageFrameMouseOver, ... -> image handle
	std::map<std::string, int32_t> snos;       // snoTiledStyle, snoFont, snoBtnTiledStyleNormal, ...
	std::map<std::string, std::array<float, 4>> colors;  // rgbaTint, rgbaForeground, rgbaTextColor, ... (0-1)
	int32_t text_list = -1;                    // hText: string list SNO and label hash
	uint32_t text_hash = 0;
	std::string text;                          // the entry's text in the store's locale, when found
	std::string text_label;
	int32_t parent_ui = -1;                    // hParentStyle: dialog SNO and control/style name hash
	uint32_t parent_hash = 0;
	int32_t template_ui = -1;                  // hTemplate: dialog SNO and template name hash
	uint32_t template_hash = 0;
};

struct UiOverride {
	std::string path;  // szPathToControl: a control name inside the template
	UiStyle style;     // only the changed fields
};

struct UiControl {
	std::string name;
	UiStyle style;
	std::vector<UiOverride> overrides;  // ptTemplateInstanceConfig[].tStyleOverrides
	std::vector<UiControl> children;
};

struct UiDialog {
	int32_t id = -1;
	std::string name;
	UiControl root;
	std::vector<UiControl> templates;
	std::vector<std::pair<std::string, UiStyle>> styles;  // ptStyles: name and style
};

// `texts` (optional) resolves hText in the store's locale.
UiDialog load_ui_dialog(SnoStore &store, const TypeDefs &defs, int32_t id, Texts *texts = nullptr);
UiStyle ui_style_from(const json::Value &style, SnoStore *store = nullptr, Texts *texts = nullptr);

// A tiled style's first piece: its type (NSlice, TiledWindowPieces, HorizontalTiledWindowPieces,
// VertTiledWindowPieces, WindowPieces), image scale and padding, its image handles by field name
// (hCornerFrames as hCornerFrames0..3), its numbers (flags) and its int arrays (NSlice's two slice
// position arrays, as "slices_a" and "slices_b").
struct UiTiledStyle {
	int32_t id = -1;
	std::string type;
	float scale = 1;
	int32_t padding = 0;
	std::map<std::string, uint32_t> images;
	std::map<std::string, double> num;
	std::map<std::string, std::vector<int32_t>> arrays;
};
UiTiledStyle load_tiled_style(SnoStore &store, const TypeDefs &defs, int32_t id);

}  // namespace sw::game
