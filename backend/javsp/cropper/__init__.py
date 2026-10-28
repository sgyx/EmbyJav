from javsp.cropper.interface import Cropper, DefaultCropper


def get_cropper() -> Cropper:
    """EmbyJav：只用默认裁剪（取背景图右半边做海报），去掉了 slimeface 人脸识别"""
    return DefaultCropper()
