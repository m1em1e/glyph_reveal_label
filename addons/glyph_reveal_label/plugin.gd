@tool
extends EditorPlugin
## GlyphRevealLabel 插件入口。
##
## 组件本身通过 class_name 全局可用：
##   GlyphRevealLabel（组件，继承 Label）
##   RevealGlyph（内部字符节点）
## 所以这里不需要注册自定义类型或菜单项，启用插件即可在检查器里拖入
## addons/glyph_reveal_label/glyph_reveal_label.tscn 使用。
