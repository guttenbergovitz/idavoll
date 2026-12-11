// Tailwind plugin: "lucide-<name>" classes from deps/lucide/icons (ISC licence).
// Same mask technique as vendor/heroicons.js, so icons inherit currentColor.
const plugin = require("tailwindcss/plugin")
const fs = require("fs")
const path = require("path")

module.exports = plugin(function ({ matchComponents, theme }) {
  const iconsDir = path.join(__dirname, "../../deps/lucide/icons")
  const values = {}
  fs.readdirSync(iconsDir)
    .filter((file) => file.endsWith(".svg"))
    .forEach((file) => {
      const name = path.basename(file, ".svg")
      values[name] = { name, fullPath: path.join(iconsDir, file) }
    })

  matchComponents(
    {
      lucide: ({ name, fullPath }) => {
        // Thinner stroke than Lucide's default 2 to match the hairline style.
        const content = encodeURIComponent(
          fs.readFileSync(fullPath).toString().replace(/\r?\n|\r/g, "").replace(/stroke-width="2"/, 'stroke-width="1.5"')
        )
        return {
          [`--lucide-${name}`]: `url('data:image/svg+xml;utf8,${content}')`,
          "-webkit-mask": `var(--lucide-${name})`,
          mask: `var(--lucide-${name})`,
          // Lucide SVGs carry a fixed 24px size; without this the mask is cropped, not scaled.
          "-webkit-mask-size": "100% 100%",
          "mask-size": "100% 100%",
          "mask-repeat": "no-repeat",
          "background-color": "currentColor",
          "vertical-align": "middle",
          display: "inline-block",
          width: theme("spacing.6"),
          height: theme("spacing.6"),
        }
      },
    },
    { values }
  )
})
