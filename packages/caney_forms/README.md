# caney_forms

[caney](https://github.com/Boriken-Dev/caney)'s host for forms described by
[guatiao](https://github.com/Boriken-Dev/guatiao). Pass the form's model to
`CaneyForm` or `showCaneyFormDialog`. See [the API](AGENTS.md) for the save
and dismissal contract.

```yaml
dependencies:
  caney:
    git:
      url: https://github.com/Boriken-Dev/caney.git
      ref: <commit>
  caney_forms:
    git:
      url: https://github.com/Boriken-Dev/caney.git
      ref: <same commit>
      path: packages/caney_forms
dependency_overrides:
  guatiao:
    git:
      url: https://github.com/Boriken-Dev/guatiao.git
      path: bindings/dart/guatiao
      ref: 79c9a64b01e60d3d44edd3fdc5939d329a4fec40
  guatiao_intake:
    git:
      url: https://github.com/Boriken-Dev/guatiao.git
      path: bindings/dart/guatiao_intake
      ref: 79c9a64b01e60d3d44edd3fdc5939d329a4fec40
```

An app needs the two overrides because guatiao_flutter refers to the
published bindings. Keep them at the package's guatiao_flutter commit.
The bindings' build hooks need Rust on native platforms. A web app loads
guatiao's WebAssembly module before making a model. The module and its
loading are the app's.
