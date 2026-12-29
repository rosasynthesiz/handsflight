using System;
using System.Runtime.InteropServices;

namespace HandsFlight
{
    // UI Automation as Windows declares it. Errors come back as numbers, because an exception for each control that
    // has just gone would cost more than the whole map. Methods that nobody calls are only there to keep the order.

    static class Uia
    {
        public const int Button = 50000, Calendar = 50001, CheckBox = 50002, ComboBox = 50003, Edit = 50004, Hyperlink = 50005, Image = 50006, ListItem = 50007,
            Menu = 50009, MenuBar = 50010, MenuItem = 50011, RadioButton = 50013, Slider = 50015, Spinner = 50016, TabItem = 50019, Text = 50020,
            TreeItem = 50024, Custom = 50025, DataItem = 50029, Document = 50030, SplitButton = 50031, Window = 50032, Pane = 50033,
            HeaderItem = 50035, TitleBar = 50037;

        public const int RuntimeId = 30000, BoundingRectangle = 30001, ProcessId = 30002, ControlType = 30003, LocalizedControlType = 30004, Name = 30005, AcceleratorKey = 30006,
            HasKeyboardFocus = 30008, IsKeyboardFocusable = 30009, IsEnabled = 30010, AutomationId = 30011, ClassName = 30012, HelpText = 30013,
            IsPassword = 30019, NativeWindowHandle = 30020, IsOffscreen = 30022, FrameworkId = 30024,
            HasExpandCollapse = 30028, HasInvoke = 30031, HasRangeValue = 30033, HasSelectionItem = 30036, HasText = 30040, HasToggle = 30041, HasValue = 30043,
            ValueIsReadOnly = 30046, RangeValue = 30047, ExpandState = 30070, IsModal = 30077, IsSelected = 30079, ToggleState = 30086, AriaRole = 30101, AriaProperties = 30102, IsDialog = 30174;

        public const int InvokePattern = 10000, ValuePattern = 10002, RangeValuePattern = 10003, ExpandCollapsePattern = 10005, SelectionItemPattern = 10010,
            TextPattern = 10014, TogglePattern = 10015, LegacyPattern = 10018;

        public const int Element = 1, Children = 2, Descendants = 4, Subtree = 7;

        /// Never waits longer than this for a program. Our own limits are shorter; this one only ends calls that nobody waits for any more.
        const uint Patience = 700;

        public static IUIAutomation2 Create()
        {
            var uia = (IUIAutomation2)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("e22ad333-b25f-460c-83d0-0581107395c9")));
            uia.put_ConnectionTimeout(Patience);
            uia.put_TransactionTimeout(Patience);
            return uia;
        }
    }

    [StructLayout(LayoutKind.Sequential)]
    struct RECT { public int left, top, right, bottom; }

    [StructLayout(LayoutKind.Sequential)]
    struct POINT { public int x, y; }

    [ComImport, Guid("34723aff-0c9d-49d0-9896-7ab52df8cd8a"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IUIAutomation2
    {
        [PreserveSig] int CompareElements(IUIAutomationElement a, IUIAutomationElement b, out int same);
        void _CompareRuntimeIds();
        [PreserveSig] int GetRootElement(out IUIAutomationElement? e);
        [PreserveSig] int ElementFromHandle(IntPtr window, out IUIAutomationElement? e);
        [PreserveSig] int ElementFromPoint(POINT p, out IUIAutomationElement? e);
        [PreserveSig] int GetFocusedElement(out IUIAutomationElement? e);
        void _GetRootElementBuildCache();
        [PreserveSig] int ElementFromHandleBuildCache(IntPtr window, IUIAutomationCacheRequest cache, out IUIAutomationElement? e);
        [PreserveSig] int ElementFromPointBuildCache(POINT p, IUIAutomationCacheRequest cache, out IUIAutomationElement? e);
        [PreserveSig] int GetFocusedElementBuildCache(IUIAutomationCacheRequest cache, out IUIAutomationElement? e);
        [PreserveSig] int CreateTreeWalker(IUIAutomationCondition c, out IUIAutomationTreeWalker w);
        [PreserveSig] int get_ControlViewWalker(out IUIAutomationTreeWalker w);
        void _ContentViewWalker();
        void _RawViewWalker();
        void _RawViewCondition();
        [PreserveSig] int get_ControlViewCondition(out IUIAutomationCondition c);
        void _ContentViewCondition();
        [PreserveSig] int CreateCacheRequest(out IUIAutomationCacheRequest r);
        [PreserveSig] int CreateTrueCondition(out IUIAutomationCondition c);
        void _CreateFalseCondition();
        [PreserveSig] int CreatePropertyCondition(int property, [MarshalAs(UnmanagedType.Struct)] object value, out IUIAutomationCondition c);
        void _CreatePropertyConditionEx();
        [PreserveSig] int CreateAndCondition(IUIAutomationCondition a, IUIAutomationCondition b, out IUIAutomationCondition c);
        void _CreateAndConditionFromArray();
        void _CreateAndConditionFromNativeArray();
        [PreserveSig] int CreateOrCondition(IUIAutomationCondition a, IUIAutomationCondition b, out IUIAutomationCondition c);
        void _CreateOrConditionFromArray();
        [PreserveSig] int CreateOrConditionFromNativeArray([MarshalAs(UnmanagedType.LPArray, SizeParamIndex = 1)] IUIAutomationCondition[] parts, int count, out IUIAutomationCondition c);
        [PreserveSig] int CreateNotCondition(IUIAutomationCondition a, out IUIAutomationCondition c);
        void _AddAutomationEventHandler();
        void _RemoveAutomationEventHandler();
        void _AddPropertyChangedEventHandlerNativeArray();
        void _AddPropertyChangedEventHandler();
        void _RemovePropertyChangedEventHandler();
        void _AddStructureChangedEventHandler();
        void _RemoveStructureChangedEventHandler();
        void _AddFocusChangedEventHandler();
        void _RemoveFocusChangedEventHandler();
        void _RemoveAllEventHandlers();
        void _IntNativeArrayToSafeArray();
        void _IntSafeArrayToNativeArray();
        void _RectToVariant();
        void _VariantToRect();
        void _SafeArrayToRectNativeArray();
        void _CreateProxyFactoryEntry();
        void _get_ProxyFactoryMapping();
        void _GetPropertyProgrammaticName();
        void _GetPatternProgrammaticName();
        void _PollForPotentialSupportedPatterns();
        void _PollForPotentialSupportedProperties();
        void _CheckNotSupported();
        void _get_ReservedNotSupportedValue();
        void _get_ReservedMixedAttributeValue();
        void _ElementFromIAccessible();
        void _ElementFromIAccessibleBuildCache();
        [PreserveSig] int get_AutoSetFocus(out int on);
        [PreserveSig] int put_AutoSetFocus(int on);
        [PreserveSig] int get_ConnectionTimeout(out uint ms);
        [PreserveSig] int put_ConnectionTimeout(uint ms);
        [PreserveSig] int get_TransactionTimeout(out uint ms);
        [PreserveSig] int put_TransactionTimeout(uint ms);
    }

    [ComImport, Guid("352ffba8-0973-437c-a61f-f64cafd81df9"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IUIAutomationCondition { }

    [ComImport, Guid("b32a92b5-bc25-4078-9c08-d7ee95c48e03"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IUIAutomationCacheRequest
    {
        [PreserveSig] int AddProperty(int property);
        [PreserveSig] int AddPattern(int pattern);
        void _Clone();
        void _get_TreeScope();
        [PreserveSig] int put_TreeScope(int scope);
        void _get_TreeFilter();
        [PreserveSig] int put_TreeFilter(IUIAutomationCondition filter);
        void _get_AutomationElementMode();
        [PreserveSig] int put_AutomationElementMode(int mode);
    }

    [ComImport, Guid("14314595-b4bc-4055-95f2-58f2e42c9855"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IUIAutomationElementArray
    {
        [PreserveSig] int get_Length(out int n);
        [PreserveSig] int GetElement(int i, out IUIAutomationElement? e);
    }

    [ComImport, Guid("4042c624-389c-4afc-a630-9df854a541fc"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IUIAutomationTreeWalker
    {
        void _GetParentElement();
        void _GetFirstChildElement();
        void _GetLastChildElement();
        void _GetNextSiblingElement();
        void _GetPreviousSiblingElement();
        void _NormalizeElement();
        [PreserveSig] int GetParentElementBuildCache(IUIAutomationElement e, IUIAutomationCacheRequest cache, out IUIAutomationElement? parent);
        void _GetFirstChildElementBuildCache();
        void _GetLastChildElementBuildCache();
        void _GetNextSiblingElementBuildCache();
        void _GetPreviousSiblingElementBuildCache();
        /// The element itself or the nearest one around it that fits, or the desktop when none does.
        [PreserveSig] int NormalizeElementBuildCache(IUIAutomationElement e, IUIAutomationCacheRequest cache, out IUIAutomationElement? fits);
    }

    [ComImport, Guid("d22108aa-8ac5-49a5-837b-37bbb3d7591e"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IUIAutomationElement
    {
        [PreserveSig] int SetFocus();
        void _GetRuntimeId();
        [PreserveSig] int FindFirst(int scope, IUIAutomationCondition c, out IUIAutomationElement? e);
        [PreserveSig] int FindAll(int scope, IUIAutomationCondition c, out IUIAutomationElementArray? all);
        [PreserveSig] int FindFirstBuildCache(int scope, IUIAutomationCondition c, IUIAutomationCacheRequest cache, out IUIAutomationElement? e);
        [PreserveSig] int FindAllBuildCache(int scope, IUIAutomationCondition c, IUIAutomationCacheRequest cache, out IUIAutomationElementArray? all);
        [PreserveSig] int BuildUpdatedCache(IUIAutomationCacheRequest cache, out IUIAutomationElement? e);
        [PreserveSig] int GetCurrentPropertyValue(int property, [MarshalAs(UnmanagedType.Struct)] out object? value);
        void _GetCurrentPropertyValueEx();
        [PreserveSig] int GetCachedPropertyValue(int property, [MarshalAs(UnmanagedType.Struct)] out object? value);
        void _GetCachedPropertyValueEx();
        void _GetCurrentPatternAs();
        void _GetCachedPatternAs();
        [PreserveSig] int GetCurrentPattern(int pattern, [MarshalAs(UnmanagedType.IUnknown)] out object? p);
        void _GetCachedPattern();
        void _GetCachedParent();
        [PreserveSig] int GetCachedChildren(out IUIAutomationElementArray? all);
        void _CurrentProcessId();
        void _CurrentControlType();
        void _CurrentLocalizedControlType();
        [PreserveSig] int get_CurrentName([MarshalAs(UnmanagedType.BStr)] out string? s);
        void _CurrentAcceleratorKey();
        void _CurrentAccessKey();
        void _CurrentHasKeyboardFocus();
        void _CurrentIsKeyboardFocusable();
        void _CurrentIsEnabled();
        void _CurrentAutomationId();
        void _CurrentClassName();
        void _CurrentHelpText();
        void _CurrentCulture();
        void _CurrentIsControlElement();
        void _CurrentIsContentElement();
        void _CurrentIsPassword();
        void _CurrentNativeWindowHandle();
        void _CurrentItemType();
        void _CurrentIsOffscreen();
        void _CurrentOrientation();
        void _CurrentFrameworkId();
        void _CurrentIsRequiredForForm();
        void _CurrentItemStatus();
        void _CurrentBoundingRectangle();
        void _CurrentLabeledBy();
        void _CurrentAriaRole();
        void _CurrentAriaProperties();
        void _CurrentIsDataValidForForm();
        void _CurrentControllerFor();
        void _CurrentDescribedBy();
        void _CurrentFlowsTo();
        void _CurrentProviderDescription();
        [PreserveSig] int get_CachedProcessId(out int v);
        [PreserveSig] int get_CachedControlType(out int v);
        [PreserveSig] int get_CachedLocalizedControlType([MarshalAs(UnmanagedType.BStr)] out string? s);
        [PreserveSig] int get_CachedName([MarshalAs(UnmanagedType.BStr)] out string? s);
        [PreserveSig] int get_CachedAcceleratorKey([MarshalAs(UnmanagedType.BStr)] out string? s);
        void _CachedAccessKey();
        [PreserveSig] int get_CachedHasKeyboardFocus(out int v);
        [PreserveSig] int get_CachedIsKeyboardFocusable(out int v);
        [PreserveSig] int get_CachedIsEnabled(out int v);
        [PreserveSig] int get_CachedAutomationId([MarshalAs(UnmanagedType.BStr)] out string? s);
        [PreserveSig] int get_CachedClassName([MarshalAs(UnmanagedType.BStr)] out string? s);
        [PreserveSig] int get_CachedHelpText([MarshalAs(UnmanagedType.BStr)] out string? s);
        void _CachedCulture();
        void _CachedIsControlElement();
        void _CachedIsContentElement();
        [PreserveSig] int get_CachedIsPassword(out int v);
        [PreserveSig] int get_CachedNativeWindowHandle(out IntPtr v);
        void _CachedItemType();
        [PreserveSig] int get_CachedIsOffscreen(out int v);
        void _CachedOrientation();
        [PreserveSig] int get_CachedFrameworkId([MarshalAs(UnmanagedType.BStr)] out string? s);
        void _CachedIsRequiredForForm();
        void _CachedItemStatus();
        [PreserveSig] int get_CachedBoundingRectangle(out RECT r);
        void _CachedLabeledBy();
        [PreserveSig] int get_CachedAriaRole([MarshalAs(UnmanagedType.BStr)] out string? s);
        [PreserveSig] int get_CachedAriaProperties([MarshalAs(UnmanagedType.BStr)] out string? s);
    }

    [ComImport, Guid("fb377fbe-8ea6-46d5-9c73-6499642d3059"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IUIAutomationInvokePattern { [PreserveSig] int Invoke(); }

    [ComImport, Guid("94cf8058-9b8d-4ab9-8bfd-4cd0a33c8c70"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IUIAutomationTogglePattern { [PreserveSig] int Toggle(); }

    [ComImport, Guid("a8efa66a-0fda-421a-9194-38021f3578ea"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IUIAutomationSelectionItemPattern
    {
        [PreserveSig] int Select();
        [PreserveSig] int AddToSelection();
        void _RemoveFromSelection();
        [PreserveSig] int get_CurrentIsSelected(out int selected);
    }

    [ComImport, Guid("619be086-1f4e-4ee4-bafa-210128738730"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IUIAutomationExpandCollapsePattern
    {
        [PreserveSig] int Expand();
        [PreserveSig] int Collapse();
        [PreserveSig] int get_CurrentExpandCollapseState(out int state);
    }

    [ComImport, Guid("828055ad-355b-4435-86d5-3b51c14a9b1b"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IUIAutomationLegacyIAccessiblePattern
    {
        void _Select();
        [PreserveSig] int DoDefaultAction();
    }

    [ComImport, Guid("a94cd8b1-0844-4cd6-9d2d-640537ab39e9"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IUIAutomationValuePattern
    {
        [PreserveSig] int SetValue([MarshalAs(UnmanagedType.BStr)] string s);
        [PreserveSig] int get_CurrentValue([MarshalAs(UnmanagedType.BStr)] out string? s);
        [PreserveSig] int get_CurrentIsReadOnly(out int v);
    }

    [ComImport, Guid("59213f4f-7346-49e5-b120-80555987a148"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IUIAutomationRangeValuePattern
    {
        [PreserveSig] int SetValue(double v);
        [PreserveSig] int get_CurrentValue(out double v);
        [PreserveSig] int get_CurrentIsReadOnly(out int v);
        [PreserveSig] int get_CurrentMaximum(out double v);
        [PreserveSig] int get_CurrentMinimum(out double v);
    }

    [ComImport, Guid("32eba289-3583-42c9-9c59-3b6d9a1e9b6a"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IUIAutomationTextPattern
    {
        void _RangeFromPoint();
        void _RangeFromChild();
        [PreserveSig] int GetSelection(out IUIAutomationTextRangeArray? all);
        void _GetVisibleRanges();
        [PreserveSig] int get_DocumentRange(out IUIAutomationTextRange? r);
    }

    [ComImport, Guid("ce4ae76a-e717-4c98-81ea-47371d028eb6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IUIAutomationTextRangeArray
    {
        [PreserveSig] int get_Length(out int n);
        [PreserveSig] int GetElement(int i, out IUIAutomationTextRange? r);
    }

    [ComImport, Guid("a543cc6a-f4ae-494b-8239-c814481187a8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IUIAutomationTextRange
    {
        void _Clone();
        void _Compare();
        void _CompareEndpoints();
        void _ExpandToEnclosingUnit();
        void _FindAttribute();
        void _FindText();
        void _GetAttributeValue();
        void _GetBoundingRectangles();
        void _GetEnclosingElement();
        [PreserveSig] int GetText(int max, [MarshalAs(UnmanagedType.BStr)] out string? s);
    }
}
