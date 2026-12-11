program Example;
uses SysUtils, Generics.Collections, blaise.di, blaise.di.observer;
type
  IClock = interface
    function Name(): string;
  end;
  TClock = class(TObject, IClock)
    function Name(): string;
  end;
  TRepository = class end;
  TUsers = class(TRepository)
    Clock: IClock;
    constructor Create(const AClock: IClock);
  end;
  TLogObserver = class(TObject, IContainerObserver)
    procedure OnEvent(const Event: TContainerEvent);
  end;
  IWidgetFactory = interface
    function CreateWidget(): TObject;
  end;
  TWidgetFactory = class(TObject, IWidgetFactory)
    function CreateWidget(): TObject;
  end;
function TClock.Name(): string;
begin Result := 'clock'; end;
constructor TUsers.Create(const AClock: IClock);
begin inherited Create(); Clock := AClock; end;
function TWidgetFactory.CreateWidget(): TObject;
begin Result := TObject.Create(); end;
procedure TLogObserver.OnEvent(const Event: TContainerEvent);
begin
  if Event.Kind = cekInitializationCompleted then
    WriteLn('Initialized ', Event.TypeName, ' [', Event.Qualifier, ']');
end;
function MakeUsers(Container: TContainer): TUsers;
begin Result := TUsers.Create(Container.InstanceOf<IClock>()); end;
var
  Builder: TContainerBuilder;
  Container: TContainer;
  Registration: TRegistration<TUsers>;
  Users: TUsers;
  Repositories: TList<TRepository>;
  Factory: IWidgetFactory;
begin
  Builder := ContainerBuilder();
  Builder.WithObserver(TLogObserver.Create());
  Builder.RegisterInstance<IClock>(TClock.Create());
  Builder.RegisterInstance<IWidgetFactory>(TWidgetFactory.Create());
  Registration := Builder.RegisterFactory<TUsers>(@MakeUsers, 'primary');
  Registration := Registration.Eager();
  Registration.Expose<TRepository>();
  Container := Builder.Build();
  Users := Container.InstanceOf<TUsers>('primary');
  Repositories := Container.ListOf<TRepository>('primary');
  Factory := Container.InstanceOf<IWidgetFactory>();
  if (Repositories.Count <> 1) or (Repositories[0] <> Users) or
     (Factory.CreateWidget() = nil) then Halt(1);
  WriteLn('Repositories: ', Repositories.Count, ', dependency: ', Users.Clock.Name());
end.
