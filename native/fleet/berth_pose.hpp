static uintptr_t berth_method_name, transform_setter_name;
static GDExtensionMethodBindPtr set_boat_transform;
static GDExtensionVariantGetInternalPtrFunc berth_arg[4];
static GDExtensionInterfaceVariantNewNil nil_variant;

static void move_berthed(void*,void*,const void*const* args,void*){
    auto boat=object_from_id(*static_cast<const int64_t*>(args[0]));
    if(!boat)return;
    double phase=*static_cast<const double*>(args[1]), yaw=*static_cast<const double*>(args[2]);
    const Vec center=*static_cast<const Vec*>(args[3]);
    float y=float(yaw+std::sin(phase*0.37)*0.03), r=float(std::sin(phase*1.1)*0.025);
    float cy=cosf(y), sy=sinf(y), cr=cosf(r), sr=sinf(r);
    float transform[]={cy*cr,-cy*sr,sy,sr,cr,0,-sy*cr,sy*sr,cy,center.x,float(std::sin(phase*1.4)*0.12),center.y};
    const void* argument[]={transform};
    call_bound_method(set_boat_transform,boat,argument,nullptr);
}
static void berth_call(void*,void*,const void*const* args,int64_t argc,void* out,GDExtensionCallError* e){
    nil_variant(out);
    if(argc!=4){e->error=GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;return;}
    const Type arg_types[]={I,F,F,V};
    const void* raw[4];
    for(int i=0;i<4;++i){
        if(type_of(args[i])!=arg_types[i]){e->error=GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;e->argument=i;e->expected=arg_types[i];return;}
        raw[i]=berth_arg[i](const_cast<void*>(args[i]));
    }
    e->error=GDEXTENSION_CALL_OK;
    move_berthed(nullptr,nullptr,raw,nullptr);
}
