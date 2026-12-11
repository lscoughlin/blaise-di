# Blaise DI

Blaise DI is a typed dependency injection container for Blaise applications. Register services during startup, then build a container that resolves those services and supplies their constructor dependencies.

## What it provides

- **Typed registration.** Register an existing instance or a factory. Use qualifiers to distinguish registrations of the same type.
- **Shared services.** A factory runs on first use by default. Call `Eager()` to initialize it when the container is built. Use `Expose<T>()` to make the same instance available through an interface or base class.
- **Single and multiple lookups.** `InstanceOf<T>()` returns the first matching registration. `ListOf<T>()` returns all matches in registration order.
- **Concurrent resolution.** Threads and fibres can share a built container. Concurrent lookups wait for the same initialization attempt, and dependency cycles are reported with a chain. Services are responsible for their own thread safety.
- **Observability.** An optional `IContainerObserver` receives lookup and initialization events for logging or metrics.

## Quick example

Register a message source and a greeter. The greeter’s factory looks up the source and passes it to the constructor.

```pascal
program Greeting;

uses blaise.di;

type
  IMessageSource = interface
    function Text(): string;
  end;

  TMessageSource = class(TObject, IMessageSource)
    function Text(): string;
  end;

  TGreeter = class
    Source: IMessageSource;
    constructor Create(const ASource: IMessageSource);
    procedure Greet();
  end;

function TMessageSource.Text(): string;
begin
  Result := 'Hello from Blaise DI';
end;

constructor TGreeter.Create(const ASource: IMessageSource);
begin
  inherited Create();
  Source := ASource;
end;

procedure TGreeter.Greet();
begin
  WriteLn(Source.Text());
end;

function MakeGreeter(Container: TContainer): TGreeter;
begin
  Result := TGreeter.Create(Container.InstanceOf<IMessageSource>());
end;

var
  Builder: TContainerBuilder;
  Container: TContainer;
  Greeter: TGreeter;
begin
  Builder := ContainerBuilder();
  Builder.RegisterInstance<IMessageSource>(TMessageSource.Create());
  Builder.RegisterFactory<TGreeter>(@MakeGreeter);
  Container := Builder.Build();
  Greeter := Container.InstanceOf<TGreeter>();
  Greeter.Greet();
end.
```

The [complete example](examples/basic/src/main/pascal/Example.pas) also shows qualified lookups, eager initialization, exposure through a base class, and an observer.

## Build and test

Use PasBuild and a Blaise `0.17.0-SNAPSHOT` compiler or later. Run these commands from the repository root.

```sh
BLAISE="$(command -v blaise)"
pasbuild compile --compiler "$BLAISE"
timeout 60s pasbuild test --compiler "$BLAISE"
(cd examples/basic && pasbuild compile --compiler "$BLAISE" && target/di-example)
```

To use the library in another PasBuild project, run `pasbuild install --compiler "$BLAISE"` here, declare a dependency on `blaise-di` version `0.1.0-SNAPSHOT` in the consuming project, and import `blaise.di`. Use the `--no-incremental` compiler option with the current source-based artifact.

- [API and usage guide](doc/usage.adoc)
- [Container and concurrency design](doc/design.adoc)
