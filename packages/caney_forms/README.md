# caney_forms

[caney](https://github.com/Boriken-Dev/caney)'s host for forms described by
[guatiao](https://github.com/Boriken-Dev/guatiao). Pass the form's model to
`CaneyForm`, in a page or in the dialog of `showCaneyFormDialog`. See [the API](AGENTS.md) for the save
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
      ref: 825fe35aec7845e0475bb3d4be6cac9f208107de
  guatiao_intake:
    git:
      url: https://github.com/Boriken-Dev/guatiao.git
      path: bindings/dart/guatiao_intake
      ref: 825fe35aec7845e0475bb3d4be6cac9f208107de
```

An app needs the two overrides because guatiao_flutter refers to the
published bindings. Keep them at the package's guatiao_flutter commit.
The bindings' build hooks need Rust on native platforms. A web app loads
guatiao's WebAssembly module before making a model. The module and its
loading are the app's.
