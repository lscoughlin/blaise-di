unit blaise.di;

interface

uses
  SysUtils, Generics.Collections, blaise.di.observer, blaise.di.resolver;

type
  TContainer = class;
  TFactoryMethod<T> = reference to function(Container: TContainer): T;
  TDIGetter<T> = reference to function(Container: TContainer): T;

  TDIKey<T> = class
    static var Slot: Int;
    static function Key(): Pointer;
    static function Name(): string;
  end;

  TDIBox<T> = class
    Value: T;
    constructor Create(const AValue: T);
  end;

  TDIEntry = class
  private
    FKey: Pointer;
    FQualifier: string;
    FRegistrationId: Int;
  public
    constructor Create(AKey: Pointer; const AQualifier: string; ARegistrationId: Int);
    property Key: Pointer read FKey;
    property Qualifier: string read FQualifier;
    property RegistrationId: Int read FRegistrationId;
  end;
  TDITypedEntry<T> = class(TDIEntry)
  private
    FGetter: TDIGetter<T>;
  public
    constructor Create(AKey: Pointer; const AQualifier: string; ARegistrationId: Int;
      const AGetter: TDIGetter<T>);
    property Getter: TDIGetter<T> read FGetter;
  end;

  TDIRegistrationBase = class
  protected
    Entries: TList<TDIEntry>;
    Qualifier: string;
    DeclaredType: string;
    IsEager: Boolean;
  public
    constructor Create();
    procedure Initialize(Container: TContainer); virtual; abstract;
  end;

  TDISource<T> = class
    Instance: T;
    FCreator: TFactoryMethod<T>;
    HasInstance: Boolean;
    RegistrationId: Int;
    Qualifier: string;
    DeclaredType: string;
  public
    function Initialize(Context: TObject): TObject;
    function Adapter<U>(): TDIGetter<U>;
    function GetValue(Container: TContainer): T;
  end;

  TRegistration<T> = class(TDIRegistrationBase)
  private
    Source: TDISource<T>;
  public
    function Expose<U>(): TRegistration<T>;
    function Eager(): TRegistration<T>;
    procedure Initialize(Container: TContainer); override;
  end;

  TContainer = class
  private
    FEntries: TList<TDIEntry>;
    FResolver: TDIResolver;
    FObserver: IContainerObserver;
  public
    constructor Create();
    function InstanceOf<T>(const Qualifier: string = ''): T;
    function ListOf<T>(const Qualifier: string = ''): TList<T>;
  end;

  TContainerBuilder = class
  private
    FRegistrations: TList<TDIRegistrationBase>;
    FObserver: IContainerObserver;
  public
    constructor Create();
    function RegisterInstance<T>(const Instance: T;
      const Qualifier: string = ''): TRegistration<T>;
    function RegisterFactory<T>(const Factory: TFactoryMethod<T>;
      const Qualifier: string = ''): TRegistration<T>;
    function WithObserver(const Observer: IContainerObserver): TContainerBuilder;
    function Build(): TContainer;
  end;

function ContainerBuilder(): TContainerBuilder;

implementation

static function TDIKey<T>.Key(): Pointer;
begin Result := @Slot; end;
static function TDIKey<T>.Name(): string;
var K: TDIKey<T>;
begin
  K := TDIKey<T>.Create();
  Result := K.ToString();
  if (Length(Result) > 8) and (Copy(Result, 0, 7) = 'TDIKey<') and
     (Result[Length(Result) - 1] = '>') then
    Result := Copy(Result, 7, Length(Result) - 8);
end;

constructor TDIBox<T>.Create(const AValue: T);
begin Value := AValue; end;
constructor TDIEntry.Create(AKey: Pointer; const AQualifier: string; ARegistrationId: Int);
begin
  FKey := AKey; FQualifier := AQualifier; FRegistrationId := ARegistrationId;
end;
constructor TDITypedEntry<T>.Create(AKey: Pointer; const AQualifier: string;
  ARegistrationId: Int; const AGetter: TDIGetter<T>);
begin
  inherited Create(AKey, AQualifier, ARegistrationId);
  FGetter := AGetter;
end;
constructor TDIRegistrationBase.Create();
begin Entries := TList<TDIEntry>.Create(); end;
constructor TContainer.Create();
begin
  FEntries := TList<TDIEntry>.Create();
end;
constructor TContainerBuilder.Create();
begin FRegistrations := TList<TDIRegistrationBase>.Create(); end;

function ContainerBuilder(): TContainerBuilder;
begin Result := TContainerBuilder.Create(); end;

function TDISource<T>.Initialize(Context: TObject): TObject;
var FactoryResult: T;
begin
  FactoryResult := Self.FCreator(TContainer(Context));
  Result := TDIBox<T>.Create(FactoryResult);
end;

function TDISource<T>.GetValue(Container: TContainer): T;
var Init: TDIInitializer; Box: TObject;
begin
  if HasInstance then Exit(Instance);
  Init := function(Context: TObject): TObject
    begin Result := Self.Initialize(Context); end;
  Box := Container.FResolver.Resolve(RegistrationId, DeclaredType, Qualifier, Init, Container);
  Result := TDIBox<T>(Box).Value;
end;

function TDISource<T>.Adapter<U>(): TDIGetter<U>;
begin
  Result := function(Container: TContainer): U
    begin Result := Self.GetValue(Container); end;
end;

procedure TRegistration<T>.Initialize(Container: TContainer);
var V: T;
begin V := Source.GetValue(Container); end;

function TRegistration<T>.Expose<U>(): TRegistration<T>;
var Entry: TDITypedEntry<U>; I: Int;
begin
  for I := 0 to Entries.Count - 1 do
    if Entries[I].Key = TDIKey<U>.Key() then Exit(Self);
  Entry := TDITypedEntry<U>.Create(TDIKey<U>.Key(), Qualifier,
    Source.RegistrationId, Source.Adapter<U>());
  Entries.Add(Entry);
  Result := Self;
end;

function TRegistration<T>.Eager(): TRegistration<T>;
begin IsEager := True; Result := Self; end;

function TContainerBuilder.RegisterInstance<T>(const Instance: T;
  const Qualifier: string): TRegistration<T>;
var Entry: TDITypedEntry<T>; Source: TDISource<T>; Getter: TDIGetter<T>;
begin
  Result := TRegistration<T>.Create();
  Source := TDISource<T>.Create();
  Source.Instance := Instance;
  Source.HasInstance := True;
  Source.RegistrationId := FRegistrations.Count;
  Source.Qualifier := Qualifier;
  Source.DeclaredType := TDIKey<T>.Name();
  Result.Source := Source;
  Result.Qualifier := Qualifier;
  Result.DeclaredType := Source.DeclaredType;
  Getter := function(Container: TContainer): T
    begin Result := Source.GetValue(Container); end;
  Entry := TDITypedEntry<T>.Create(TDIKey<T>.Key(), Qualifier,
    Source.RegistrationId, Getter);
  Result.Entries.Add(Entry);
  FRegistrations.Add(Result);
end;

function TContainerBuilder.RegisterFactory<T>(const Factory: TFactoryMethod<T>;
  const Qualifier: string): TRegistration<T>;
var Entry: TDITypedEntry<T>; Source: TDISource<T>; Getter: TDIGetter<T>;
begin
  if not Assigned(Factory) then
    raise Exception.Create('A factory must be provided');
  Result := TRegistration<T>.Create();
  Source := TDISource<T>.Create();
  Source.FCreator := Factory;
  Source.RegistrationId := FRegistrations.Count;
  Source.Qualifier := Qualifier;
  Source.DeclaredType := TDIKey<T>.Name();
  Result.Source := Source;
  Result.Qualifier := Qualifier;
  Result.DeclaredType := Source.DeclaredType;
  Getter := function(Container: TContainer): T
    begin Result := Source.GetValue(Container); end;
  Entry := TDITypedEntry<T>.Create(TDIKey<T>.Key(), Qualifier,
    Source.RegistrationId, Getter);
  Result.Entries.Add(Entry);
  FRegistrations.Add(Result);
end;

function TContainerBuilder.WithObserver(const Observer: IContainerObserver): TContainerBuilder;
begin FObserver := Observer; Result := Self; end;

function TContainerBuilder.Build(): TContainer;
var I, J: Int; Reg: TDIRegistrationBase; Started: Int64;
  Eager: TList<TDIRegistrationBase>; Observer: IContainerObserver;
begin
  Observer := FObserver;
  Started := DIObserverClock(Observer);
  try
    Result := TContainer.Create();
    Result.FObserver := Observer;
    Result.FResolver := TDIResolver.Create(FRegistrations.Count, Observer);
    Eager := TList<TDIRegistrationBase>.Create();
    for I := 0 to FRegistrations.Count - 1 do
    begin
      Reg := FRegistrations[I];
      for J := 0 to Reg.Entries.Count - 1 do Result.FEntries.Add(Reg.Entries[J]);
      if Reg.IsEager then Eager.Add(Reg);
    end;
    for I := 0 to Eager.Count - 1 do Eager[I].Initialize(Result);
    DIReport(Observer, cekBuildCompleted, ceoSucceeded, '', '', Started);
  except
    DIReport(Observer, cekBuildCompleted, ceoFailed, '', '', Started);
    raise;
  end;
end;

function TContainer.InstanceOf<T>(const Qualifier: string): T;
var I: Int; Entry: TDIEntry; TypedEntry: TDITypedEntry<T>; Started: Int64; Name: string;
begin
  Started := DIObserverClock(FObserver);
  Name := '';
  if FObserver <> nil then Name := TDIKey<T>.Name();
  try
    for I := 0 to FEntries.Count - 1 do
    begin
      Entry := FEntries[I];
      if (Entry.Key = TDIKey<T>.Key()) and (Entry.Qualifier = Qualifier) then
      begin
        TypedEntry := TDITypedEntry<T>(Entry);
        Result := TypedEntry.Getter(Self);
        DIReport(FObserver, cekInstanceLookupCompleted, ceoSucceeded, Name, Qualifier, Started);
        Exit;
      end;
    end;
  except
    DIReport(FObserver, cekInstanceLookupCompleted, ceoFailed, Name, Qualifier, Started);
    raise;
  end;
  if Name = '' then Name := TDIKey<T>.Name();
  DIReport(FObserver, cekInstanceLookupCompleted, ceoMissing, Name, Qualifier, Started);
  raise EDIRegistrationMissing.Create('No registration for ' + Name + ' qualifier ''' + Qualifier + '''');
end;

function TContainer.ListOf<T>(const Qualifier: string): TList<T>;
var I: Int; Entry: TDIEntry; TypedEntry: TDITypedEntry<T>; Started: Int64; Name: string;
begin
  Started := DIObserverClock(FObserver);
  Name := '';
  if FObserver <> nil then Name := TDIKey<T>.Name();
  try
    Result := TList<T>.Create();
    for I := 0 to FEntries.Count - 1 do
    begin
      Entry := FEntries[I];
      if (Entry.Key = TDIKey<T>.Key()) and (Entry.Qualifier = Qualifier) then
      begin
        TypedEntry := TDITypedEntry<T>(Entry);
        Result.Add(TypedEntry.Getter(Self));
      end;
    end;
    DIReport(FObserver, cekListLookupCompleted, ceoSucceeded, Name, Qualifier, Started);
  except
    DIReport(FObserver, cekListLookupCompleted, ceoFailed, Name, Qualifier, Started);
    raise;
  end;
end;

end.
