// Ning&bazik1337. All dynamically sent private messages require exact ABI checks.
#pragma once
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <initializer_list>
#include <cstring>
#include <cstdlib>
namespace LF27ABI {
inline bool type(const char *actual,const char *expected) {
    if(!actual||!expected)return false;
    while(*actual && strchr("rnNoORV",*actual))++actual;
    while(*expected && strchr("rnNoORV",*expected))++expected;
    if(*actual=='@' && *expected=='@')return (actual[1]=='?')==(expected[1]=='?');
    return strcmp(actual,expected)==0;
}
inline bool method(Class cls,SEL sel,const char *ret,std::initializer_list<const char *> args) {
    Method m=cls?class_getInstanceMethod(cls,sel):nullptr;
    if(!m||method_getNumberOfArguments(m)!=args.size()+2)return false;
    char *t=method_copyReturnType(m);bool ok=type(t,ret);free(t);
    unsigned i=2;
    for(const char *arg:args){t=method_copyArgumentType(m,i++);ok=ok&&type(t,arg);free(t);}
    return ok;
}
inline bool object(id obj,const char *sel,const char *ret,std::initializer_list<const char *> args={}) {
    return obj && method(object_getClass(obj),sel_registerName(sel),ret,args);
}
inline bool protocolMethod(Protocol *protocol,const char *name,const char *ret,std::initializer_list<const char *> args={}) {
    if(!protocol)return false;
    SEL sel=sel_registerName(name);
    objc_method_description d=protocol_getMethodDescription(protocol,sel,NO,YES);
    if(!d.types)d=protocol_getMethodDescription(protocol,sel,YES,YES);
    if(!d.types)return false;
    NSMethodSignature *s=[NSMethodSignature signatureWithObjCTypes:d.types];
    if(s.numberOfArguments!=args.size()+2||!type(s.methodReturnType,ret))return false;
    unsigned i=2;for(const char *arg:args)if(!type([s getArgumentTypeAtIndex:i++],arg))return false;
    return true;
}
inline id get(id obj,const char *sel) {
    return object(obj,sel,"@")?((id(*)(id,SEL))objc_msgSend)(obj,sel_registerName(sel)):nil;
}
inline bool boolean(id obj,const char *sel) {
    return object(obj,sel,"B") && ((bool(*)(id,SEL))objc_msgSend)(obj,sel_registerName(sel));
}
inline void set(id obj,const char *sel,id value) {
    if(object(obj,sel,"v",{"@"}))((void(*)(id,SEL,id))objc_msgSend)(obj,sel_registerName(sel),value);
}
inline long long integer(id obj,const char *sel,long long fallback=0) {
    return object(obj,sel,"q")?((long long(*)(id,SEL))objc_msgSend)(obj,sel_registerName(sel)):fallback;
}
inline void setInteger(id obj,const char *sel,long long value) {
    if(object(obj,sel,"v",{"q"}))((void(*)(id,SEL,long long))objc_msgSend)(obj,sel_registerName(sel),value);
}
inline void invalidate(id token,NSString *reason) {set(token,"invalidateWithReason:",reason);}
inline id ivarObject(id obj,const char *name) {
    if(!obj)return nil;
    Ivar v=class_getInstanceVariable(object_getClass(obj),name);
    const char *t=v?ivar_getTypeEncoding(v):nullptr;
    return t&&t[0]=='@'?object_getIvar(obj,v):nil;
}
}
